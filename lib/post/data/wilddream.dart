/// WildDream Art post and page parsing + guest transport.
///
/// List pages (art index / keyword search / artist gallery)
/// carry one thumbnail per work:
/// `/Public/uploads/artwork/<uid>/thumb/<id>.webp` with alt
/// text `<title> by <author>`, linked to `/Art/view/<id>`.
/// Detail pages carry the `preview/<id>.webp` image whose alt
/// text is `<title> by <author>, <tag1>, <tag2>, ...` — the
/// tags live there, not in the page's Tag section — plus
/// labelled fields (Artwork ID, Publish Time, Rating,
/// `N user(s) favorited this work`). Shapes checked against
/// live captures 2026-12-06/07 (fixtures in
/// `test/post/data/fixtures/wilddream/`, constructed from the
/// research report's extracted pages).
///
/// The full-size image URL pattern is unverified, so the
/// preview image stands in as `file`/`sample` (the
/// FurAffinity precedent) instead of guessing a URL that may
/// 404. Pagination is likewise unverified (`?p=2` returned
/// the identical first page live), so reads are a single
/// honest page: later pages are empty rather than a loop of
/// duplicates.
///
/// Everything here is defensive: a list item that fails to
/// parse is skipped, while a page that is not WildDream at
/// all (anti-bot wall / error page) is a readable
/// [WildDreamException] so the transport can fall back to
/// the mirror host.
library;

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

final _logger = Logger('WildDream');

/// Whether [post] is only a WildDream list card, not the
/// full detail: cards carry no date (epoch), no fav count
/// and usually no tags. The shared detail/cache code uses
/// this to fetch the detail instead of presenting the card
/// as a completed detail (the FurAffinity partial pattern).
bool isWildDreamPartialPost(Post post) =>
    post.createdAt.millisecondsSinceEpoch == 0;

String _extensionOf(String? url, String fallback) {
  if (url == null) return fallback;
  final String path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
  final int dot = path.lastIndexOf('.');
  if (dot < 0) return fallback;
  final String ext = path.substring(dot + 1);
  return RegExp(r'^[a-z0-9]{2,5}$').hasMatch(ext) ? ext : fallback;
}

/// Artwork media pattern: `/Public/uploads/artwork/<uid>/
/// (thumb|preview)/<id>.<ext>`.
final RegExp _artworkMediaPattern = RegExp(
  r'/Public/uploads/artwork/(\d+)/(thumb|preview)/(\d+)\.([A-Za-z0-9]+)',
);

/// Normalizes an artwork media URL: absolutized, and its
/// host rewritten to the mirror/static host the site's own
/// pages point at (the host that served media live), so
/// images load even when the canonical host walls Dio/the
/// image loader. Non-artwork URLs are only absolutized
/// against the mirror.
String wildDreamMediaUrl(String url) {
  final String trimmed = url.trim();
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri == null) return trimmed;
  final String path = uri.path.startsWith('/') ? uri.path : '/${uri.path}';
  // Strip the inert `updatetime=` cache-buster (often empty).
  return '$wildDreamMirrorBaseUrl$path';
}

/// The preview URL derived from a thumbnail URL (same
/// artwork dir, `thumb` -> `preview` segment).
String wildDreamPreviewUrl(String thumbnailUrl) =>
    wildDreamMediaUrl(thumbnailUrl).replaceFirst('/thumb/', '/preview/');

/// The thumbnail URL derived from a preview URL.
String wildDreamThumbUrl(String previewUrl) =>
    wildDreamMediaUrl(previewUrl).replaceFirst('/preview/', '/thumb/');

/// Splits image alt text `<title> by <author>[, <tags...>]`
/// into its parts. Tags keep the site's order and raw text
/// (mostly Chinese; chips gloss them, search sends them
/// verbatim).
({String title, String? author, List<String> tags}) wildDreamParseAlt(
  String alt,
) {
  final String text = alt.trim();
  final RegExpMatch? match = RegExp(
    r'^(.*) by ([^,]+)(?:, (.*))?$',
  ).firstMatch(text);
  if (match == null) {
    return (title: text, author: null, tags: const []);
  }
  final String tagText = match.group(3)?.trim() ?? '';
  return (
    title: match.group(1)!.trim(),
    author: match.group(2)!.trim(),
    tags: tagText.isEmpty
        ? const []
        : tagText
              .split(',')
              .map((tag) => tag.trim())
              .where((tag) => tag.isNotEmpty)
              .toList(),
  );
}

/// Whether [html] looks like a WildDream page at all, as
/// opposed to an anti-bot wall / error page served with a
/// 200. Used by the transport to decide a host failed even
/// without an HTTP error status.
bool wildDreamHtmlLooksUsable(String html) {
  if (html.trim().isEmpty) return false;
  final String lower = html.toLowerCase();
  const List<String> wallMarkers = [
    'cloudflare',
    'captcha',
    'verify you are human',
    'are you a robot',
    'access denied',
    'just a moment',
  ];
  final bool hasContent =
      lower.contains('wilddream') ||
      lower.contains('/public/uploads/artwork/') ||
      lower.contains('artwork id');
  if (!hasContent) return false;
  // A real page can mention none of the wall markers; a wall
  // page that name-drops the site still carries one and no
  // artwork media.
  if (!lower.contains('/public/uploads/artwork/') &&
      wallMarkers.any(lower.contains)) {
    return false;
  }
  return true;
}

Post _wildDreamPost({
  required int id,
  required int uploaderId,
  required String? uploaderName,
  required String title,
  required String preview,
  required String file,
  required List<String> tags,
  int width = 400,
  int height = 400,
  DateTime? createdAt,
  Rating rating = Rating.s,
  int favCount = 0,
  String? description,
}) {
  return Post(
    id: id,
    file: file,
    sample: file,
    preview: preview,
    width: width,
    height: height,
    ext: _extensionOf(file, 'webp'),
    size: 0,
    variants: null,
    tags: {'general': tags},
    uploaderId: uploaderId,
    uploaderName: uploaderName,
    createdAt: createdAt ?? DateTime.fromMillisecondsSinceEpoch(0),
    updatedAt: null,
    // No votes on WildDream; favorites are the score
    // surrogate (FurAffinity precedent).
    score: favCount,
    vote: null,
    isDeleted: false,
    rating: rating,
    favCount: favCount,
    isFavorited: false,
    // No comment count is visible to guests (login-gated).
    commentCount: 0,
    description: description ?? title,
    sources: [
      wildDreamPostUrl(id),
      if (uploaderName != null && uploaderName.isNotEmpty)
        wildDreamUserUrl(uploaderName),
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

/// One parsed WildDream list item from its thumbnail [img],
/// or `null` when it cannot be parsed (a malformed item must
/// not break the grid). The author link near the thumbnail
/// wins over the alt text when present.
Post? wildDreamPostFromItem(Element img) {
  try {
    final String src = img.attributes['src']?.trim() ?? '';
    final RegExpMatch? media = _artworkMediaPattern.firstMatch(src);
    if (media == null) return null;
    final int uploaderId = int.parse(media.group(1)!);
    final int id = int.parse(media.group(3)!);
    if (id <= 0) return null;
    final String thumb = wildDreamMediaUrl(src);
    final String preview = src.contains('/preview/')
        ? thumb
        : wildDreamPreviewUrl(src);
    final String thumbUrl = src.contains('/thumb/')
        ? thumb
        : wildDreamThumbUrl(src);
    final alt = wildDreamParseAlt(img.attributes['alt'] ?? '');
    String title = alt.title;
    String? author = alt.author;
    // Nearby title/author links (the item's own anchors):
    // walk up a few ancestors looking for this work's title
    // link and a /user/<name> author link.
    Element? node = img.parent;
    for (int depth = 0; depth < 4 && node != null; depth++) {
      for (final Element link in node.querySelectorAll('a[href]')) {
        final String href = link.attributes['href'] ?? '';
        final WildDreamLink? parsed = parseWildDreamLink(
          href.startsWith('http') ? href : '$wildDreamBaseUrl$href',
        );
        if (parsed == null) continue;
        if (parsed.kind == 'user' && parsed.username != null) {
          author ??= parsed.username;
          final String text = link.text.trim();
          if (text.isNotEmpty) author = text;
        }
        if (parsed.kind == 'post' && parsed.postId == id) {
          final String text = link.text.trim();
          if (text.isNotEmpty && title.isEmpty) title = text;
        }
      }
      if (author != null && title.isNotEmpty) break;
      node = node.parent;
    }
    final int width = int.tryParse(img.attributes['width'] ?? '') ?? 400;
    final int height = int.tryParse(img.attributes['height'] ?? '') ?? 400;
    return _wildDreamPost(
      id: id,
      uploaderId: uploaderId,
      uploaderName: author,
      title: title,
      preview: thumbUrl,
      // Full size is unverified: preview stands in as file.
      file: preview,
      tags: alt.tags,
      width: width > 0 ? width : 400,
      height: height > 0 ? height : 400,
    );
  } on Object catch (e) {
    _logger.debug('Skipping unparseable WildDream item', {'error': e});
    return null;
  }
}

/// A parsed WildDream list page (art index, keyword search
/// or artist gallery): the posts on it, deduped by artwork
/// id in page order. `hasNextPage` is always false —
/// pagination is unverified, so the read is one honest page
/// instead of a duplicate loop.
///
/// A page with no artwork items but WildDream page markers
/// is an honest empty result; a page that is not WildDream
/// at all throws [WildDreamException].
({List<Post> posts, bool hasNextPage}) wildDreamListPageFromHtml(String html) {
  if (!wildDreamHtmlLooksUsable(html)) {
    throw const WildDreamException(
      'WildDream answered with a page the app could not read '
      '(anti-bot wall or error page). Try again later.',
    );
  }
  final Document doc = parse(html);
  final List<Post> posts = [];
  final Set<int> seen = {};
  for (final Element img in doc.querySelectorAll('img[src]')) {
    final Post? post = wildDreamPostFromItem(img);
    if (post != null && seen.add(post.id)) posts.add(post);
  }
  return (posts: posts, hasNextPage: false);
}

/// Parses a WildDream publish time (`2026-11-23 12:47`, no
/// timezone stated). Treated as UTC+8 (the site's home
/// timezone) and converted to the UTC instant.
DateTime? wildDreamParseDate(String text) {
  final RegExpMatch? match = RegExp(
    r'(\d{4})-(\d{2})-(\d{2})[ T](\d{2}):(\d{2})',
  ).firstMatch(text);
  if (match == null) return null;
  return DateTime.utc(
    int.parse(match.group(1)!),
    int.parse(match.group(2)!),
    int.parse(match.group(3)!),
    int.parse(match.group(4)!),
    int.parse(match.group(5)!),
  ).subtract(const Duration(hours: 8));
}

/// The rating of a detail page's Rating label: General is
/// Safe; any other label (the ToS edge-content labels) maps
/// to Questionable until a real example is observed.
Rating wildDreamRatingFromLabel(String? label) {
  if (label == null) return Rating.s;
  return label.trim().toLowerCase().startsWith('general') ? Rating.s : Rating.q;
}

String _bodyText(Document doc) => doc.body?.text ?? '';

String? _fieldAfterLabel(String text, String label) {
  final RegExpMatch? match = RegExp(
    '${RegExp.escape(label)}\\s*[：:]\\s*([^\\n]+)',
  ).firstMatch(text);
  return match?.group(1)?.trim();
}

String _detailDescriptionBody(Document doc, String title) {
  for (final String selector in [
    '.description',
    '#description',
    '[class*="desc"]',
  ]) {
    final String text = doc.querySelector(selector)?.text.trim() ?? '';
    if (text.isNotEmpty && text != title) return text;
  }
  const List<String> reject = [
    'welcome to wilddream',
    'favorited this work',
    'artwork id',
    'publish time',
    'please log in',
    'more artworks by',
    'intended for all ages',
    'serving ',
    'author of banner',
  ];
  for (final Element p in doc.querySelectorAll('p')) {
    final String text = p.text.trim();
    if (text.length < 20 || text == title) continue;
    final String lower = text.toLowerCase();
    if (reject.any(lower.contains)) continue;
    return text;
  }
  return '';
}

/// The post of a WildDream detail page (`/Art/view/<id>`),
/// merging the labelled fields and the preview image's alt
/// tags onto the cached [listPost] when given (its thumbnail
/// survives; detail date/rating/fav count/tags win).
///
/// Throws [WildDreamException] when the page carries no
/// usable artwork (deleted, or a wall/error page).
Post wildDreamPostFromDetailHtml(String html, {int? id, Post? listPost}) {
  if (!wildDreamHtmlLooksUsable(html)) {
    throw const WildDreamException(
      'That WildDream post is unavailable (deleted, or the '
      'site answered with a wall/error page).',
    );
  }
  final Document doc = parse(html);
  final String text = _bodyText(doc);

  Element? previewImg;
  RegExpMatch? previewMedia;
  for (final Element img in doc.querySelectorAll('img[src]')) {
    final String src = img.attributes['src'] ?? '';
    final RegExpMatch? media = _artworkMediaPattern.firstMatch(src);
    if (media == null) continue;
    final int mediaId = int.parse(media.group(3)!);
    if (id != null && mediaId != id) continue;
    // Prefer the preview image over the more-artworks thumbs.
    if (media.group(2) == 'preview' || previewImg == null) {
      previewImg = img;
      previewMedia = media;
      if (media.group(2) == 'preview') break;
    }
  }
  final int? labelledId = int.tryParse(
    _fieldAfterLabel(text, 'Artwork ID') ?? '',
  );
  final int postId =
      labelledId ??
      (previewMedia != null ? int.parse(previewMedia.group(3)!) : null) ??
      id ??
      listPost?.id ??
      0;
  if (postId <= 0 || previewImg == null) {
    throw const WildDreamException(
      'That WildDream post is unavailable (deleted, or the '
      'site answered with a wall/error page).',
    );
  }

  final alt = wildDreamParseAlt(previewImg.attributes['alt'] ?? '');
  String title = alt.title;
  if (title.isEmpty) {
    for (final Element h in doc.querySelectorAll('h1')) {
      final String heading = h.text.trim();
      if (heading.isNotEmpty &&
          !heading.toLowerCase().contains('welcome to wilddream') &&
          heading.toLowerCase() != 'author') {
        title = heading;
        break;
      }
    }
  }
  if (title.isEmpty) title = listPost?.description.trim() ?? '';

  String? author = alt.author ?? listPost?.uploaderName;
  for (final Element link in doc.querySelectorAll('a[href]')) {
    final String href = link.attributes['href'] ?? '';
    final WildDreamLink? parsed = parseWildDreamLink(
      href.startsWith('http') ? href : '$wildDreamBaseUrl$href',
    );
    if (parsed != null && parsed.kind == 'user') {
      final String linkText = link.text.trim();
      author = linkText.isNotEmpty ? linkText : parsed.username;
      break;
    }
  }

  final int favCount =
      int.tryParse(
        RegExp(
              r'(\d+)\s+users?\s*(?:\(users\))?\s*favorited this work',
            ).firstMatch(text)?.group(1) ??
            '',
      ) ??
      listPost?.favCount ??
      0;
  final DateTime createdAt =
      wildDreamParseDate(_fieldAfterLabel(text, 'Publish Time') ?? '') ??
      (listPost != null && !isWildDreamPartialPost(listPost)
          ? listPost.createdAt
          : DateTime.fromMillisecondsSinceEpoch(0));
  final Rating rating = wildDreamRatingFromLabel(
    _fieldAfterLabel(text, 'Rating'),
  );
  final String body = _detailDescriptionBody(doc, title);
  final String description = [
    if (title.isNotEmpty) title,
    if (body.isNotEmpty && body != title) body,
  ].join('\n\n');
  final String preview = wildDreamMediaUrl(
    previewImg.attributes['src']!.trim(),
  );
  final List<String> tags = alt.tags.isNotEmpty
      ? alt.tags
      : listPost?.tags['general'] ?? const [];

  return _wildDreamPost(
    id: postId,
    uploaderId: previewMedia != null
        ? int.parse(previewMedia.group(1)!)
        : listPost?.uploaderId ?? 0,
    uploaderName: author,
    title: title,
    preview: listPost?.preview ?? wildDreamThumbUrl(preview),
    // Full size is unverified: preview stands in as file.
    file: preview.contains('/preview/')
        ? preview
        : wildDreamPreviewUrl(preview),
    tags: tags,
    width: listPost?.width ?? 400,
    height: listPost?.height ?? 400,
    createdAt: createdAt,
    rating: rating,
    favCount: favCount,
    description: description,
  );
}

/// A minimal WildDream user from their gallery page: the
/// username is the identity, the numeric id comes from the
/// artwork paths, and the avatar is used only when the page
/// itself carries one (the avatar uid does not reliably
/// match the artwork uid, so it is never derived). Returns
/// `null` when the gallery has no works, so an unknown (or
/// workless) user cannot be confirmed.
User? wildDreamUserFromGalleryHtml(String html, {required String username}) {
  final ({List<Post> posts, bool hasNextPage}) page;
  try {
    page = wildDreamListPageFromHtml(html);
  } on WildDreamException {
    return null;
  }
  if (page.posts.isEmpty) return null;
  final Document doc = parse(html);
  String? avatarUrl;
  for (final Element img in doc.querySelectorAll('img[src]')) {
    final String src = img.attributes['src'] ?? '';
    if (src.contains('/Public/uploads/avatar/')) {
      avatarUrl = wildDreamMediaUrl(src);
      break;
    }
  }
  return User(
    id: page.posts.first.uploaderId,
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

/// Host that last answered a WildDream read this run, so a
/// walled canonical host is not retried first on every page.
/// The fallback still runs if the preferred host fails.
String? _wildDreamPreferredHost;

/// Test hook: forget the remembered transport host.
void wildDreamResetPreferredHost() => _wildDreamPreferredHost = null;

/// One guest HTML GET against WildDream with ordered host
/// fallback: the canonical `www.wilddream.net` first, then
/// the mirror `static.zjuapa.com` (or the last host that
/// answered first, once one has). A host fails on an HTTP
/// error status, a network error, or a 200 wall/error page
/// ([wildDreamHtmlLooksUsable]). When both fail, the thrown
/// [WildDreamException] names each host and its exact
/// failure (HTTP status or error), so the phone test shows
/// precisely what happened. Sequential reads only — the
/// site is a small nonprofit.
Future<String> wildDreamHtmlGet(
  Dio dio,
  String path, {
  Map<String, dynamic>? queryParameters,
  CancelToken? cancelToken,
  String? preferredHost,
}) async {
  final String? first = _wildDreamPreferredHost ?? preferredHost;
  final List<String> hosts = [
    if (first != null && wildDreamTransportHosts.contains(first)) first,
    ...wildDreamTransportHosts.where((host) => host != first),
  ];
  final List<String> failures = [];
  int? lastStatus;
  for (final String host in hosts) {
    final String hostName = Uri.parse(host).host;
    try {
      final Response response = await dio.get(
        '$host$path',
        queryParameters: queryParameters,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.plain,
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      final int status = response.statusCode ?? 200;
      if (status >= 400) {
        lastStatus = status;
        failures.add('$hostName: HTTP $status');
        continue;
      }
      final Object? data = response.data;
      if (data is String && wildDreamHtmlLooksUsable(data)) {
        _wildDreamPreferredHost = host;
        return data;
      }
      failures.add('$hostName: HTTP $status unreadable/wall page');
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
      final int? status = e.response?.statusCode;
      if (status != null) {
        lastStatus = status;
        failures.add('$hostName: HTTP $status');
      } else {
        failures.add('$hostName: ${e.message ?? e.type.name}');
      }
    }
  }
  throw WildDreamException(
    'WildDream did not answer (${failures.join('; ')}). '
    '$wildDreamUnavailableHelp',
    statusCode: lastStatus,
  );
}

/// Fetches the post a WildDream link points at as guest, for
/// the shared References/tag-sync/template paths. Returns
/// `null` when the link is not a WildDream post link.
Future<Post?> fetchWildDreamPostByLink(
  Dio dio,
  String link, {
  CancelToken? cancelToken,
}) async {
  final WildDreamLink? parsed = parseWildDreamLink(link);
  if (parsed == null || parsed.kind != 'post' || parsed.postId == null) {
    return null;
  }
  final String html = await wildDreamHtmlGet(
    dio,
    '/Art/view/${parsed.postId}',
    cancelToken: cancelToken,
  );
  return wildDreamPostFromDetailHtml(html, id: parsed.postId);
}
