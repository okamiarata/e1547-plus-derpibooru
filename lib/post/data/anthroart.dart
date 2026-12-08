/// anthro.art post and page parsing.
///
/// List data is embedded JSON in the HTML, not an XHR: list
/// pages carry `let postsData = '{...}'` (a single-quoted,
/// slash-escaped JSON string) plus `let tagsData = '[...]'`
/// (the site-wide top tags), and detail pages carry
/// `createPostViewer({...})` plus server-rendered `.p-info`
/// HTML (title, artist, date, description). The shapes were
/// checked against live captures (fixtures in
/// `test/post/data/fixtures/anthroart/`, fetched 2026-12-06).
///
/// Rating is two-step: list items only carry `isNsfw` (0/1), so
/// a list post is `e` when flagged and `s` otherwise (Teen
/// collapses to Safe in lists — lossy, but nothing 18+ is ever
/// shown as Safe, and guests never receive NSFW items at all).
/// The detail page's `viewType` upgrades it: 1 Everyone -> `s`,
/// 2 Teen -> `q`, 3 Adult / 4 Explicit / 5 Explicit-G -> `e`.
///
/// Everything here is defensive: a list item that fails to parse
/// is skipped (the grid shows the rest), while a page without
/// its embedded JSON at all is a readable [AnthroArtException]
/// (the site changed, or answered with a block/error page).

library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

final _logger = Logger('AnthroArt');

/// The rating of a detail page's `viewType` tier.
Rating anthroArtRatingFromViewType(Object? viewType) {
  final int? tier = _intOrNull(viewType);
  return switch (tier) {
    1 => Rating.s,
    2 => Rating.q,
    3 || 4 || 5 => Rating.e,
    _ => Rating.s,
  };
}

/// The rating of a list item's `isNsfw` flag (int `0`/`1` in
/// list JSON, bool in detail JSON).
Rating anthroArtRatingFromIsNsfw(Object? isNsfw) =>
    _isTruthy(isNsfw) ? Rating.e : Rating.s;

bool _isTruthy(Object? value) =>
    value == true || value == 1 || value == '1' || value == 'true';

int? _intOrNull(Object? value) =>
    value is num ? value.round() : int.tryParse(value?.toString() ?? '');

int _int(Object? value) => _intOrNull(value) ?? 0;

String? _string(Object? value) {
  if (value is! String) return null;
  final String trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

Map<String, dynamic> _map(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), item));
  }
  return const {};
}

String _extensionOf(String? url, String fallback) {
  if (url == null) return fallback;
  final String path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
  final int dot = path.lastIndexOf('.');
  if (dot < 0) return fallback;
  final String ext = path.substring(dot + 1);
  return RegExp(r'^[a-z0-9]{2,5}$').hasMatch(ext) ? ext : fallback;
}

/// Extracts the JSON assigned to [name] in an anthro.art page:
/// `let postsData = '{...}';` (single- or double-quoted JSON
/// string, slash-escaped) or a bare object/array literal.
/// Returns `null` when the assignment is absent or unparseable.
Object? anthroArtEmbeddedJson(String html, String name) {
  final RegExp assignment = RegExp(
    '(?:let|var|const)?\\s*${RegExp.escape(name)}\\s*=\\s*',
  );
  final RegExpMatch? match = assignment.firstMatch(html);
  if (match == null) return null;
  final int start = match.end;
  if (start >= html.length) return null;
  final String first = html[start];
  try {
    if (first == "'" || first == '"') {
      final String? literal = _quotedLiteral(html, start, first);
      if (literal == null) return null;
      return jsonDecode(_unescapeJsString(literal));
    }
    if (first == '{' || first == '[') {
      final String? literal = _balancedLiteral(html, start);
      if (literal == null) return null;
      return jsonDecode(literal);
    }
  } on Object catch (e) {
    _logger.debug('Unparseable anthro.art $name JSON', {'error': e});
    return null;
  }
  return null;
}

/// The raw contents of the quoted literal starting at [start]
/// (which points at the opening [quote]), honouring backslash
/// escapes, or `null` when it never closes.
String? _quotedLiteral(String html, int start, String quote) {
  final StringBuffer buffer = StringBuffer();
  bool escaped = false;
  for (int i = start + 1; i < html.length; i++) {
    final String char = html[i];
    if (escaped) {
      buffer.write(r'\');
      buffer.write(char);
      escaped = false;
    } else if (char == r'\') {
      escaped = true;
    } else if (char == quote) {
      return buffer.toString();
    } else {
      buffer.write(char);
    }
  }
  return null;
}

/// Recovers the JSON text from a quoted literal's raw contents:
/// only the JS-level `\'` escape is undone. Every other
/// backslash sequence (`\/`, `\\"`, `\\n`, ...) is JSON's own
/// escaping and must reach [jsonDecode] intact — undoing it
/// here would corrupt string contents (a title's escaped quote
/// would end the JSON string early).
String _unescapeJsString(String literal) => literal.replaceAll(r"\'", "'");

/// The balanced `{...}` / `[...]` literal starting at [start],
/// honouring quoted strings, or `null` when it never closes.
String? _balancedLiteral(String html, int start) {
  int depth = 0;
  String? quote;
  bool escaped = false;
  for (int i = start; i < html.length; i++) {
    final String char = html[i];
    if (quote != null) {
      if (escaped) {
        escaped = false;
      } else if (char == r'\') {
        escaped = true;
      } else if (char == quote) {
        quote = null;
      }
      continue;
    }
    if (char == "'" || char == '"') {
      quote = char;
    } else if (char == '{' || char == '[') {
      depth++;
    } else if (char == '}' || char == ']') {
      depth--;
      if (depth == 0) return html.substring(start, i + 1);
    }
  }
  return null;
}

/// The `createPostViewer({...})` JSON of a detail page, or
/// `null` when the page carries none.
Map<String, dynamic>? anthroArtDetailJson(String html) {
  final int call = html.indexOf('createPostViewer(');
  if (call < 0) return null;
  final int start = html.indexOf('{', call);
  if (start < 0) return null;
  final String? literal = _balancedLiteral(html, start);
  if (literal == null) return null;
  try {
    final Object? decoded = jsonDecode(literal);
    return decoded is Map ? _map(decoded) : null;
  } on Object catch (e) {
    _logger.debug('Unparseable anthro.art detail JSON', {'error': e});
    return null;
  }
}

/// One site-wide top tag from a list page's `tagsData` blob.
typedef AnthroArtTag = ({String tag, int total});

/// The top-tags list (`tagsData`) of a list page, in page
/// order. Empty when the page carries none. These are the
/// site's most-used tags overall — not any one post's tags.
List<AnthroArtTag> anthroArtTagsFromHtml(String html) {
  final Object? decoded = anthroArtEmbeddedJson(html, 'tagsData');
  if (decoded is! List) return const [];
  final List<AnthroArtTag> tags = [];
  for (final Object? item in decoded) {
    final Map<String, dynamic> map = _map(item);
    final String? tag = _string(map['tag']);
    if (tag == null) continue;
    tags.add((tag: tag, total: _int(map['total'])));
  }
  return tags;
}

/// A parsed anthro.art list page (`/posts/`, a tag search, or
/// a user gallery): the posts on it, whether a next page
/// exists (from the server-rendered `.pagenumbers` nav), and
/// the page's top-tags list.
///
/// Throws [AnthroArtException] when the page has no usable
/// `postsData` blob at all.
({List<Post> posts, bool hasNextPage, List<AnthroArtTag> tags})
anthroArtListPageFromHtml(String html, {String baseUrl = anthroArtBaseUrl}) {
  final Object? decoded = anthroArtEmbeddedJson(html, 'postsData');
  final Map<String, dynamic> blob = _map(decoded);
  final Object? items = blob['postsData'];
  if (items is! List) {
    throw const AnthroArtException(
      'anthro.art answered with a page the app could not read '
      '(no post list). Try again later.',
    );
  }
  final List<Post> posts = [];
  for (final Object? item in items) {
    final Post? post = anthroArtPostFromItem(_map(item), baseUrl: baseUrl);
    if (post != null) posts.add(post);
  }
  return (
    posts: posts,
    hasNextPage: _anthroArtHasNextPage(html),
    tags: anthroArtTagsFromHtml(html),
  );
}

bool _anthroArtHasNextPage(String html) {
  final Document doc = parse(html);
  final Element? nav = doc.querySelector('.pagenumbers');
  if (nav == null) return false;
  final int active =
      int.tryParse(nav.querySelector('.item.active')?.text.trim() ?? '') ?? 1;
  int maxPageNo = -1;
  for (final Element link in nav.querySelectorAll('a[href]')) {
    final String href = link.attributes['href'] ?? '';
    final int? pageNo = int.tryParse(
      Uri.tryParse(href)?.queryParameters['pageno'] ?? '',
    );
    if (pageNo != null && pageNo > maxPageNo) maxPageNo = pageNo;
  }
  // pageno is 0-based: the active item "1" is pageno 0, so a
  // next page exists when some link points past it.
  if (maxPageNo > active - 1) return true;
  return nav
      .querySelectorAll('a')
      .any((link) => link.text.trim().toLowerCase() == 'next');
}

/// One parsed anthro.art list item, or `null` when it cannot
/// be parsed (a malformed item must not break the grid).
///
/// The list payload has no artist, date or tags: `uploaderName`
/// is `null`, `createdAt` is the epoch and `tags` are empty
/// until the detail page fills them in. The title rides in
/// `description` (the model has no title field), like Reddit.
Post? anthroArtPostFromItem(
  Map<String, dynamic> item, {
  String baseUrl = anthroArtBaseUrl,
}) {
  try {
    final int? id = _intOrNull(item['postId']);
    final String? thumbnail = _string(item['thumbnailUrl']);
    if (id == null || id <= 0 || thumbnail == null) return null;
    final String preview = anthroArtCdnUrl(thumbnail);
    final String file = anthroArtFullImageUrl(thumbnail);
    return Post(
      id: id,
      file: file,
      sample: file,
      preview: preview,
      // No dimensions in any payload; placeholder like yerf.
      width: 400,
      height: 400,
      ext: _extensionOf(file, 'png'),
      size: 0,
      variants: null,
      // Per-post tags are not exposed to guests: none invented.
      tags: const {'general': []},
      uploaderId: 0,
      uploaderName: null,
      createdAt: DateTime.fromMillisecondsSinceEpoch(0),
      updatedAt: null,
      // No votes on anthro.art; favorites are the count below.
      score: 0,
      vote: null,
      isDeleted: false,
      rating: anthroArtRatingFromIsNsfw(item['isNsfw']),
      favCount: _int(item['totalFavorites']),
      isFavorited: false,
      commentCount: _int(item['totalComments']),
      description: _string(item['title']) ?? '',
      sources: [anthroArtPostUrl(id)],
      pools: const [],
      relationships: const Relationships(
        parentId: null,
        hasChildren: false,
        hasActiveChildren: null,
        children: [],
      ),
    );
  } on Object catch (e) {
    _logger.debug('Skipping unparseable anthro.art item', {'error': e});
    return null;
  }
}

/// Whether [post] is only an anthro.art list card (epoch
/// date, no author), not the full detail.
bool isAnthroArtPartialPost(Post post) =>
    post.createdAt.millisecondsSinceEpoch == 0 && post.uploaderName == null;

/// Parses an anthro.art date (`Sep 24th, 2026 @ 3:45AM`), or
/// `null` when it does not match that shape.
DateTime? anthroArtParseDate(String text) {
  final String cleaned = text
      .trim()
      .replaceAllMapped(
        RegExp(r'(\d)(st|nd|rd|th)\b'),
        (match) => match.group(1)!,
      )
      .replaceAll(RegExp(r'\s+'), ' ');
  final RegExpMatch? match = RegExp(
    r'^([A-Za-z]{3,9}) (\d{1,2}), (\d{4}) @ (\d{1,2}):(\d{2})(AM|PM)$',
    caseSensitive: false,
  ).firstMatch(cleaned);
  if (match == null) return null;
  const Map<String, int> months = {
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'aug': 8,
    'sep': 9,
    'oct': 10,
    'nov': 11,
    'dec': 12,
  };
  final int? month = months[match.group(1)!.substring(0, 3).toLowerCase()];
  if (month == null) return null;
  int hour = int.parse(match.group(4)!) % 12;
  if (match.group(6)!.toUpperCase() == 'PM') hour += 12;
  return DateTime(
    int.parse(match.group(3)!),
    month,
    int.parse(match.group(2)!),
    hour,
    int.parse(match.group(5)!),
  );
}

String _htmlTextWithBreaks(Element? element) {
  if (element == null) return '';
  final String html = element.innerHtml
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</p\s*>', caseSensitive: false), '\n\n');
  return parse(html).body?.text.trim() ?? '';
}

/// The post of an anthro.art detail page (`/p/<id>/`), merging
/// the `createPostViewer` JSON with the `.p-info` HTML and,
/// when given, the cached [listPost] (its thumbnail preview
/// and title survive; the detail rating/counts/description/
/// author/date win).
///
/// Throws [AnthroArtException] when the page carries no usable
/// detail JSON (deleted, NSFW-hidden from guests, or a block
/// page).
Post anthroArtPostFromDetailHtml(
  String html, {
  int? id,
  Post? listPost,
  String baseUrl = anthroArtBaseUrl,
}) {
  final Map<String, dynamic>? json = anthroArtDetailJson(html);
  if (json == null) {
    throw const AnthroArtException(
      'That anthro.art post is unavailable (deleted, or hidden '
      'from guests).',
    );
  }
  final int postId = _intOrNull(json['postId']) ?? id ?? listPost?.id ?? 0;
  if (postId <= 0) {
    throw const AnthroArtException(
      'That anthro.art post is unavailable (deleted, or hidden '
      'from guests).',
    );
  }
  final Document doc = parse(html);

  final Element? titleElement = doc.querySelector('.p-title');
  titleElement?.querySelector('.p-title-nsfw')?.remove();
  final String title = titleElement?.text.trim() ?? '';

  // The artist link is the first /<username> link in .p-by;
  // the community link (/a/<dir>) is not the author. The
  // username (from the href) is the identity the gallery
  // search needs, so it wins over the display text.
  String? username;
  for (final Element link in doc.querySelectorAll('.p-by a[href]')) {
    final AnthroArtLink? parsed = parseAnthroArtLink(
      link.attributes['href'] ?? '',
    );
    if (parsed != null && parsed.kind == 'user') {
      username = parsed.username;
      break;
    }
  }
  username ??= listPost?.uploaderName;

  final DateTime createdAt =
      anthroArtParseDate(doc.querySelector('.p-right-box-text')?.text ?? '') ??
      listPost?.createdAt ??
      DateTime.fromMillisecondsSinceEpoch(0);

  final String body = _htmlTextWithBreaks(doc.querySelector('.p-description'));
  final String listTitle = listPost?.description.trim() ?? '';
  final String effectiveTitle = title.isNotEmpty ? title : listTitle;
  final String description = [
    if (effectiveTitle.isNotEmpty) effectiveTitle,
    if (body.isNotEmpty && body != effectiveTitle) body,
  ].join('\n\n');

  final String? mainImage = _string(json['mainImageUrl']);
  final String? video = _isTruthy(json['isVideo'])
      ? _string(json['videoUrl'])
      : null;
  final String? file = video != null
      ? anthroArtCdnUrl(video)
      : mainImage != null
      ? anthroArtCdnUrl(mainImage)
      : listPost?.file;
  final String? sample = mainImage != null
      ? anthroArtCdnUrl(mainImage)
      : listPost?.sample ?? file;
  final String ext = _extensionOf(file, listPost?.ext ?? 'png');

  final Rating rating = json.containsKey('viewType')
      ? anthroArtRatingFromViewType(json['viewType'])
      : json.containsKey('isNsfw')
      ? anthroArtRatingFromIsNsfw(json['isNsfw'])
      : listPost?.rating ?? Rating.s;

  return Post(
    id: postId,
    file: file,
    sample: sample,
    preview: listPost?.preview ?? sample,
    width: listPost?.width ?? 400,
    height: listPost?.height ?? 400,
    ext: ext,
    size: 0,
    variants: file != null && const {'mp4', 'webm', 'm3u8'}.contains(ext)
        ? {'400x400': file}
        : null,
    // Per-post tags are not exposed to guests: none invented
    // from the title, author or community.
    tags: const {'general': []},
    uploaderId: 0,
    uploaderName: username,
    createdAt: createdAt,
    updatedAt: null,
    score: 0,
    vote: null,
    isDeleted: false,
    rating: rating,
    favCount: json.containsKey('totalFavorites')
        ? _int(json['totalFavorites'])
        : listPost?.favCount ?? 0,
    isFavorited: false,
    commentCount: json.containsKey('totalComments')
        ? _int(json['totalComments'])
        : listPost?.commentCount ?? 0,
    description: description,
    sources: [
      anthroArtPostUrl(postId),
      if (username != null) anthroArtUserUrl(username),
    ],
    pools: const [],
    relationships: const Relationships(
      parentId: null,
      hasChildren: false,
      hasActiveChildren: null,
      children: [],
    ),
  );
}

/// A minimal anthro.art user from their gallery page: the
/// username is the identity (there is no numeric id in the
/// guest payloads), and the avatar is the profile image whose
/// alt text names the user, when the page carries one.
/// Returns `null` when the page has no usable `postsData`
/// blob, so an unknown user cannot be confirmed.
User? anthroArtUserFromGalleryHtml(String html, {required String username}) {
  final Object? decoded = anthroArtEmbeddedJson(html, 'postsData');
  if (_map(decoded)['postsData'] is! List) return null;
  final Document doc = parse(html);
  String? avatarUrl;
  for (final Element img in doc.querySelectorAll('img[src]')) {
    if ((img.attributes['alt'] ?? '').trim() == username) {
      avatarUrl = anthroArtCdnUrl(img.attributes['src']!.trim());
      break;
    }
  }
  return User(
    id: 0,
    name: username,
    avatarId: null,
    avatarUrl: avatarUrl,
    about: const UserAbout(bio: null, comission: null),
    stats: const UserStats(
      createdAt: null,
      levelString: null,
      favoriteCount: null,
      postUpdateCount: null,
      postUploadCount: null,
      forumPostCount: null,
      commentCount: null,
      poolUpdateCount: null,
      artistUpdateCount: null,
      wikiUpdateCount: null,
      noteUpdateCount: null,
      uploadKarma: null,
      uploadSlots: null,
      positiveFeedbackCount: null,
      neutralFeedbackCount: null,
      negativeFeedbackCount: null,
    ),
  );
}

/// One guest HTML GET against anthro.art, with readable errors:
/// 404 is "not found", 403/429 are the bot/rate-limit walls,
/// anything else names the HTTP status. Sequential paged reads
/// only — the site is small and alpha.
Future<String> anthroArtHtmlGet(
  Dio dio,
  String url, {
  Map<String, dynamic>? queryParameters,
  CancelToken? cancelToken,
}) async {
  final Response response;
  try {
    response = await dio.get(
      url,
      queryParameters: queryParameters,
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.plain,
        validateStatus: (status) => status != null && status < 500,
      ),
    );
  } on DioException catch (e) {
    final int? status = e.response?.statusCode;
    if (status != null) throw _anthroArtStatusError(status);
    throw AnthroArtException(
      'Could not reach anthro.art: ${e.message ?? e.type.name}. '
      '$anthroArtUnavailableHelp',
    );
  }
  final int status = response.statusCode ?? 200;
  if (status >= 400) throw _anthroArtStatusError(status);
  final Object? data = response.data;
  if (data is String) return data;
  throw const AnthroArtException(
    'anthro.art answered with a page the app could not read. '
    'Try again later.',
  );
}

AnthroArtException _anthroArtStatusError(int status) => switch (status) {
  404 => const AnthroArtException(
    'anthro.art could not find that post or user (404).',
    statusCode: 404,
  ),
  403 => const AnthroArtException(
    'anthro.art blocked this guest request (HTTP 403). '
    'Try again later or on another connection.',
    statusCode: 403,
  ),
  429 => const AnthroArtException(
    'anthro.art rate-limited the guest request (HTTP 429). '
    'Wait a bit and try again.',
    statusCode: 429,
  ),
  _ => AnthroArtException(
    'anthro.art answered with HTTP $status. '
    '$anthroArtUnavailableHelp',
    statusCode: status,
  ),
};

/// Fetches the post an anthro.art link points at as guest, for
/// the shared References/tag-sync/template paths. Returns
/// `null` when the link is not an anthro.art post link.
Future<Post?> fetchAnthroArtPostByLink(
  Dio dio,
  String link, {
  CancelToken? cancelToken,
}) async {
  final AnthroArtLink? parsed = parseAnthroArtLink(link);
  if (parsed == null || parsed.kind != 'post' || parsed.postId == null) {
    return null;
  }
  final String html = await anthroArtHtmlGet(
    dio,
    anthroArtPostUrl(parsed.postId!),
    cancelToken: cancelToken,
  );
  return anthroArtPostFromDetailHtml(html, id: parsed.postId);
}
