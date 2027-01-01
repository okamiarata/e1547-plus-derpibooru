/// WildDream Art post and page parsing + transport.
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
/// 404. Pagination is the site's own `page=N` (index,
/// gallery and favorites query forms, HAR 2026-12-11).
///
/// Favorites (HAR 2026-12-11): the detail page's
/// `favbutton_md`/`favbutton_sm` button reads "Favorite"
/// with an empty star, or "Favorited already" (`btn-success`,
/// `onclick` unfav) once favorited; the toggle is
/// `GET /art/artwork/addfav/artworkid/<id>` /
/// `deletefav/artworkid/<id>` answering the text `1`. Both
/// need the website session, which only ever travels to
/// `www.wilddream.net` — never the mirror.
///
/// Everything here is defensive: a list item that fails to
/// parse is skipped, while a page that is not WildDream at
/// all (anti-bot wall / error page) is a readable
/// [WildDreamException] so the transport can fall back to
/// the mirror host.
library;

import 'dart:convert';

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
  bool isFavorited = false,
  String? extOverride,
  List<String>? sourcesOverride,
}) {
  return Post(
    id: id,
    file: file,
    sample: file,
    preview: preview,
    width: width,
    height: height,
    ext: extOverride ?? _extensionOf(file, 'webp'),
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
    isFavorited: isFavorited,
    // No comment count is read in the app.
    commentCount: 0,
    description: description ?? title,
    sources:
        sourcesOverride ??
        [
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
Post? wildDreamPostFromItem(Element img, {bool isFavorited = false}) {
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
    String title = _isWildDreamGarbageText(alt.title) ? '' : alt.title;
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
      isFavorited: isFavorited,
    );
  } on Object catch (e) {
    _logger.debug('Skipping unparseable WildDream item', {'error': e});
    return null;
  }
}

/// One parsed WildDream video card (index `typeid=7`, HAR
/// 2026-12-11): cover `/Public/uploads/video_cover/<id>.jpg`
/// linked to `/video/view/<id>`. The card is partial (cover
/// stands in as file, `ext: mp4` so the grid shows the play
/// badge); the detail resolves the real stream. Ids are
/// offset — video and artwork ids overlap on the site.
Post? wildDreamVideoPostFromItem(Element img) {
  try {
    final String src = img.attributes['src']?.trim() ?? '';
    final RegExpMatch? cover = RegExp(
      r'/Public/uploads/video_cover/(\d+)\.',
    ).firstMatch(src);
    if (cover == null) return null;
    final int videoId = int.parse(cover.group(1)!);
    if (videoId <= 0) return null;
    final alt = wildDreamParseAlt(img.attributes['alt'] ?? '');
    String title = alt.title;
    String? author = alt.author;
    Element? node = img.parent;
    for (int depth = 0; depth < 4 && node != null; depth++) {
      for (final Element link in node.querySelectorAll('a[href]')) {
        final String href = link.attributes['href'] ?? '';
        if (href.contains('/video/view/$videoId')) {
          final String text = link.text.trim();
          if (text.isNotEmpty && title.isEmpty) title = text;
        }
      }
      if (title.isNotEmpty) break;
      node = node.parent;
    }
    final String coverUrl = wildDreamMediaUrl(src);
    return _wildDreamPost(
      id: wildDreamVideoIdOffset + videoId,
      uploaderId: 0,
      uploaderName: author,
      title: title.isEmpty ? 'WildDream video $videoId' : title,
      preview: coverUrl,
      file: coverUrl,
      tags: ['video', ...alt.tags],
      extOverride: 'mp4',
      sourcesOverride: [
        wildDreamVideoUrl(videoId),
        if (author != null && author.isNotEmpty) wildDreamUserUrl(author),
      ],
    );
  } on Object catch (e) {
    _logger.debug('Skipping unparseable WildDream video', {'error': e});
    return null;
  }
}

/// One WildDream video detail (`/video/view/<id>`, HAR
/// 2026-12-11): the page carries the Bilibili `bvid`/`cid`
/// and cover; the playable mp4 comes from the site's own
/// `GET /art/video/getVideoURL/bvid/<bvid>/cid/<cid>`
/// answering the stream URL as plain text (signed/transient,
/// never stored beyond the post). Without bvid/cid or a
/// stream answer the cover post stands with a readable note
/// in the description instead of a broken player.
Future<Post> wildDreamVideoPost(
  Dio dio,
  int videoId, {
  CancelToken? cancelToken,
  String? preferredHost,
  String? cookie,
  Post? listPost,
}) async {
  final String html = await wildDreamHtmlGet(
    dio,
    '/video/view/$videoId',
    cancelToken: cancelToken,
    preferredHost: preferredHost,
    cookie: cookie,
  );
  final Document doc = parse(html);
  String title = listPost?.description ?? '';
  final String pageTitle = doc.querySelector('title')?.text.trim() ?? '';
  final RegExpMatch? titleMatch = RegExp(
    r'^(.*) by (.+) - WildDream',
  ).firstMatch(pageTitle);
  String? author = listPost?.uploaderName;
  if (titleMatch != null) {
    if (title.isEmpty || title.startsWith('WildDream video')) {
      title = titleMatch.group(1)!.trim();
    }
    author ??= titleMatch.group(2)!.trim();
  }
  final String? cover = RegExp(
    r'(/Public/uploads/video_cover/\d+\.[A-Za-z0-9]+)',
  ).firstMatch(html)?.group(1);
  final String coverUrl = cover != null
      ? wildDreamMediaUrl(cover)
      : (listPost?.preview ?? '');
  final String? bvid = RegExp(
    r'getVideoURL/bvid/([A-Za-z0-9]+)/cid/(\d+)',
  ).firstMatch(html)?.group(1);
  final String? cid = RegExp(
    r'getVideoURL/bvid/[A-Za-z0-9]+/cid/(\d+)',
  ).firstMatch(html)?.group(1);
  String? stream;
  if (bvid != null && cid != null) {
    try {
      final String answer = await wildDreamHtmlGet(
        dio,
        '/art/video/getVideoURL/bvid/$bvid/cid/$cid',
        cancelToken: cancelToken,
        preferredHost: preferredHost,
        cookie: cookie,
      );
      final String trimmed = answer.trim();
      if (trimmed.startsWith('http')) stream = trimmed;
    } on Object {
      stream = null;
    }
  }
  return _wildDreamPost(
    id: wildDreamVideoIdOffset + videoId,
    uploaderId: listPost?.uploaderId ?? 0,
    uploaderName: author,
    title: title.isEmpty ? 'WildDream video $videoId' : title,
    preview: coverUrl,
    file: stream ?? coverUrl,
    tags: const ['video'],
    extOverride: 'mp4',
    createdAt: DateTime.now().toUtc(),
    description: stream == null
        ? '$title\n\nWildDream did not serve a playable '
              'stream for this video; open it on the site '
              'with Browse.'
        : title,
    sourcesOverride: [
      wildDreamVideoUrl(videoId),
      if (author != null && author.isNotEmpty) wildDreamUserUrl(author),
    ],
  );
}

/// A parsed WildDream list page (art index, keyword search,
/// artist gallery or favorites): the posts on it, deduped by
/// artwork id in page order. [favorites] marks every post
/// favorited (the signed-in user's own favorites list).
/// `hasNextPage` is honest: a pagination link to a page
/// beyond [page] (or a live "Next page" link), or a full
/// index page (48 works, HAR 2026-12-11) — never a guess
/// that loops duplicates.
///
/// A page with no artwork items but WildDream page markers
/// is an honest empty result; a page that is not WildDream
/// at all throws [WildDreamException].
({List<Post> posts, bool hasNextPage}) wildDreamListPageFromHtml(
  String html, {
  int page = 1,
  bool favorites = false,
}) {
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
    final Post? post =
        wildDreamPostFromItem(img, isFavorited: favorites) ??
        wildDreamVideoPostFromItem(img);
    if (post != null && seen.add(post.id)) posts.add(post);
  }
  bool hasNextPage = posts.length >= 48;
  for (final Element link in doc.querySelectorAll('a[href]')) {
    final String href = link.attributes['href'] ?? '';
    if (href.isEmpty || href == '#') continue;
    final int? linkedPage = int.tryParse(
      Uri.tryParse(href)?.queryParameters['page'] ?? '',
    );
    if (linkedPage != null) {
      if (linkedPage > page) {
        hasNextPage = true;
        break;
      }
      continue;
    }
    if (link.text.toLowerCase().contains('next page')) {
      hasNextPage = true;
      break;
    }
  }
  return (posts: posts, hasNextPage: hasNextPage);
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

/// Whether [text] is page chrome, not the work's own words:
/// a bare hash (the detail of post 47502 served its file hash
/// as the title, phone 2026-12-11) or the site tagline the
/// description element falls back to when the work has none.
bool _isWildDreamGarbageText(String text) {
  final String trimmed = text.trim();
  if (trimmed.isEmpty) return true;
  if (RegExp(r'^[0-9A-Fa-f]{24,}$').hasMatch(trimmed)) return true;
  final String lower = trimmed.toLowerCase();
  const List<String> chrome = [
    'welcome to wilddream',
    'an original art site',
    'communication platform about animal',
    'for all ages',
    'favorited this work',
    'artwork id',
    'publish time',
    'please log in',
    'more artworks by',
    'serving ',
    'author of banner',
  ];
  return chrome.any(lower.contains);
}

String _detailDescriptionBody(Document doc, String title) {
  for (final String selector in [
    '.description',
    '#description',
    '[class*="desc"]',
  ]) {
    final String text = doc.querySelector(selector)?.text.trim() ?? '';
    if (text != title && !_isWildDreamGarbageText(text)) return text;
  }
  for (final Element p in doc.querySelectorAll('p')) {
    final String text = p.text.trim();
    if (text.length < 20 || text == title) continue;
    if (_isWildDreamGarbageText(text)) continue;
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
  String title = _isWildDreamGarbageText(alt.title) ? '' : alt.title;
  if (title.isEmpty) {
    for (final Element h in doc.querySelectorAll('h1')) {
      final String heading = h.text.trim();
      if (heading.toLowerCase() != 'author' &&
          !_isWildDreamGarbageText(heading)) {
        title = heading;
        break;
      }
    }
  }
  if (title.isEmpty) {
    final String listed = listPost?.description.trim() ?? '';
    title = _isWildDreamGarbageText(listed)
        ? 'WildDream artwork $postId'
        : listed;
  }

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
  // The favorite button element itself is the proof — the
  // page's scripts always carry the "Favorited already"
  // string for the toggle JS, so raw text would lie.
  bool? favorited;
  for (final Element button in doc.querySelectorAll('[id^="favbutton_"]')) {
    final String onclick = (button.attributes['onclick'] ?? '').toLowerCase();
    final String classes = button.className.toLowerCase();
    if (onclick.contains('unfav') ||
        classes.contains('btn-success') ||
        button.text.toLowerCase().contains('favorited already')) {
      favorited = true;
      break;
    }
    favorited = false;
  }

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
    isFavorited: favorited ?? listPost?.isFavorited ?? false,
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

/// Relative activity date (`Posted on 2周前`, HAR §339):
/// Chinese/English units, approximated from now. Unknown
/// text stays epoch (partial card, detail fills the date).
DateTime? _wildDreamRelativeDate(String text) {
  final String lower = text.toLowerCase();
  final RegExpMatch? match = RegExp(
    r'(\d+)\s*(分钟|小时|天|周|个月|月|年|minutes?|hours?|days?|weeks?|months?|years?)',
  ).firstMatch(lower);
  if (match == null) return null;
  final int amount = int.parse(match.group(1)!);
  final String unit = match.group(2)!;
  final Duration delta = switch (unit) {
    '分钟' || 'minute' || 'minutes' => Duration(minutes: amount),
    '小时' || 'hour' || 'hours' => Duration(hours: amount),
    '天' || 'day' || 'days' => Duration(days: amount),
    '周' || 'week' || 'weeks' => Duration(days: amount * 7),
    '个月' || '月' || 'month' || 'months' => Duration(days: amount * 30),
    _ => Duration(days: amount * 365),
  };
  return DateTime.now().toUtc().subtract(delta);
}

/// Post Updates from watched artists (`/art/index/activity`,
/// paged `/page/N`; §339 HAR 2026-12-14). Each work is a
/// `panel panel-default` card: heading author link/avatar +
/// relative date, preview image linked to `/Art/view/<id>`,
/// footer title/description/favorite count. Parsed per card
/// so the comment form's own avatar never becomes the
/// author (the generic list parser would take it).
({List<Post> posts, bool hasNextPage}) wildDreamActivityPageFromHtml(
  String html, {
  int page = 1,
}) {
  if (!wildDreamHtmlLooksUsable(html)) {
    throw const WildDreamException(
      'WildDream answered with a page the app could not read '
      '(anti-bot wall or error page). Try again later.',
    );
  }
  final Document doc = parse(html);
  final List<Post> posts = [];
  final Set<int> seen = {};
  for (final Element card in doc.querySelectorAll('.panel.panel-default')) {
    Element? previewImg;
    RegExpMatch? media;
    for (final Element img in card.querySelectorAll('img[src]')) {
      final RegExpMatch? match = _artworkMediaPattern.firstMatch(
        img.attributes['src'] ?? '',
      );
      if (match != null) {
        previewImg = img;
        media = match;
        break;
      }
    }
    if (previewImg == null || media == null) continue;
    final int id = int.parse(media.group(3)!);
    if (id <= 0 || !seen.add(id)) continue;
    final int uploaderId = int.parse(media.group(1)!);
    final alt = wildDreamParseAlt(previewImg.attributes['alt'] ?? '');
    String? author;
    String? authorUsername;
    final Element? heading = card.querySelector('.panel-heading');
    if (heading != null) {
      for (final Element link in heading.querySelectorAll('a[href]')) {
        final String href = link.attributes['href'] ?? '';
        final WildDreamLink? parsed = parseWildDreamLink(
          href.startsWith('http') ? href : '$wildDreamBaseUrl$href',
        );
        if (parsed?.kind == 'user' && parsed?.username != null) {
          authorUsername = parsed!.username;
          final String text = link.text.trim();
          author = text.isNotEmpty ? text : authorUsername;
          break;
        }
      }
    }
    author ??= alt.author;
    String title = _isWildDreamGarbageText(alt.title) ? '' : alt.title;
    String description = '';
    int favCount = 0;
    final Element? footer = card.querySelector('.panel-footer');
    if (footer != null) {
      for (final Element link in footer.querySelectorAll('a[href]')) {
        final String href = link.attributes['href'] ?? '';
        if (href.contains('/Art/view/$id') || href.contains('/art/view/$id')) {
          final String text = link.text.trim();
          if (text.isNotEmpty) title = text;
        }
      }
      final String footerText = footer.text
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      favCount =
          int.tryParse(
            RegExp(
                  r'Favorite[（(]\s*(\d+)\s*[）)]',
                  caseSensitive: false,
                ).firstMatch(footerText)?.group(1) ??
                '',
          ) ??
          0;
      description = footerText
          .replaceFirst(title, '')
          .replaceAll(
            RegExp(
              r'Favorite[（(]\s*\d+\s*[）)]\s*\|?\s*Comment',
              caseSensitive: false,
            ),
            '',
          )
          .trim();
    }
    if (title.isEmpty) title = 'WildDream artwork $id';
    final String preview = wildDreamMediaUrl(
      previewImg.attributes['src']!.trim(),
    );
    posts.add(
      _wildDreamPost(
        id: id,
        uploaderId: uploaderId,
        uploaderName: authorUsername ?? author,
        title: title,
        preview: preview.contains('/thumb/')
            ? preview
            : wildDreamThumbUrl(preview),
        file: preview.contains('/preview/')
            ? preview
            : wildDreamPreviewUrl(preview),
        tags: alt.tags,
        createdAt: _wildDreamRelativeDate(heading?.text ?? ''),
        favCount: favCount,
        description: description.isEmpty || description == title
            ? title
            : '$title\n\n$description',
        sourcesOverride: [
          wildDreamPostUrl(id),
          if (authorUsername != null) wildDreamUserUrl(authorUsername),
        ],
      ),
    );
  }
  bool hasNextPage = false;
  for (final Element link in doc.querySelectorAll('a[href]')) {
    final String href = link.attributes['href'] ?? '';
    final RegExpMatch? match = RegExp(
      r'/art/index/activity/page/(\d+)',
      caseSensitive: false,
    ).firstMatch(href);
    final int? linkedPage = int.tryParse(match?.group(1) ?? '');
    if (linkedPage != null && linkedPage > page) hasNextPage = true;
  }
  return (posts: posts, hasNextPage: hasNextPage);
}

/// Host that last answered a WildDream read this run, so a
/// walled canonical host is not retried first on every page.
/// The fallback still runs if the preferred host fails.
String? _wildDreamPreferredHost;

/// Test hook: forget the remembered transport host.
void wildDreamResetPreferredHost() => _wildDreamPreferredHost = null;

/// Browser-navigation headers in the HAR shape (2026-12-11):
/// www answered HTTP 403 to bare Dio reads on Okami's phone
/// (like and Favorites) while the mirror served guest pages —
/// the FurAffinity lesson, where a bare request (no Accept,
/// no sec-fetch-*) scores as a bot. No `sec-ch-ua*` hints:
/// they must agree with the agent or read as a contradiction.
Map<String, String> _wildDreamNavHeaders(String host) => {
  'Accept':
      'text/html,application/xhtml+xml,application/xml;q=0.9,'
      'image/avif,image/webp,image/apng,*/*;q=0.8,'
      'application/signed-exchange;v=b3;q=0.7',
  'Accept-Language': 'es-MX,es;q=0.9,en;q=0.8',
  'Referer': '$host/',
  'sec-fetch-dest': 'document',
  'sec-fetch-mode': 'navigate',
  'sec-fetch-site': 'same-origin',
  'sec-fetch-user': '?1',
  'Upgrade-Insecure-Requests': '1',
};

/// The favorite toggle's own request shape in the HAR: an
/// ajax GET from the artwork page itself.
Map<String, String> _wildDreamAjaxHeaders(int id, {String? referer}) => {
  'Accept': '*/*',
  // §1022 (Okami, 2026-12-25 19:55 CST): like answered
  // HTTP 403 from the grid. The site's own toggle is a
  // jQuery ajax GET; without X-Requested-With (and Origin)
  // the request does not read as that ajax call.
  'X-Requested-With': 'XMLHttpRequest',
  'Origin': wildDreamBaseUrl,
  'Accept-Language': 'es-MX,es;q=0.9,en;q=0.8',
  'Referer': referer ?? wildDreamPostUrl(id),
  'sec-fetch-dest': 'empty',
  'sec-fetch-mode': 'cors',
  'sec-fetch-site': 'same-origin',
};

/// One HTML GET against WildDream with ordered host
/// fallback: the canonical `www.wilddream.net` first, then
/// the mirror `static.zjuapa.com` (or the last host that
/// answered first, once one has). A host fails on an HTTP
/// error status, a network error, or a 200 wall/error page
/// ([wildDreamHtmlLooksUsable]). When both fail, the thrown
/// [WildDreamException] names each host and its exact
/// failure (HTTP status or error), so the phone test shows
/// precisely what happened. Sequential reads only — the
/// site is a small nonprofit.
///
/// [cookie] is the website session: it is sent to
/// `www.wilddream.net` only (which is then always tried
/// first — the mirror can only answer as guest), and the
/// mirror request explicitly carries no cookie, overriding
/// any base header the Dio was built with. A walled signed
/// www read retries once there with the transport/clearance
/// cookies stripped ([wildDreamSessionOnlyCookie]): the
/// stored clearance can be what www rejects while the
/// session itself is still good.
Future<String> wildDreamHtmlGet(
  Dio dio,
  String path, {
  Map<String, dynamic>? queryParameters,
  CancelToken? cancelToken,
  String? preferredHost,
  String? cookie,
}) async {
  final bool signedIn = cookie != null && cookie.isNotEmpty;
  final String? first = signedIn
      ? wildDreamBaseUrl
      : _wildDreamPreferredHost ?? preferredHost;
  final List<String> hosts = [
    if (first != null && wildDreamTransportHosts.contains(first)) first,
    ...wildDreamTransportHosts.where((host) => host != first),
  ];
  final List<String> failures = [];
  int? lastStatus;
  for (final String host in hosts) {
    final String hostName = Uri.parse(host).host;
    final bool sessionHere =
        signedIn && wildDreamSessionCookieAllowed(hostName);
    final String stripped = sessionHere
        ? wildDreamSessionOnlyCookie(cookie)
        : '';
    final List<String> jars = [
      if (sessionHere) cookie else '',
      if (sessionHere && stripped.isNotEmpty && stripped != cookie) stripped,
    ];
    for (final String jar in jars) {
      try {
        final Response response = await dio.get(
          '$host$path',
          queryParameters: queryParameters,
          cancelToken: cancelToken,
          options: Options(
            responseType: ResponseType.plain,
            validateStatus: (status) => status != null && status < 500,
            headers: {..._wildDreamNavHeaders(host), 'cookie': jar},
          ),
        );
        final int status = response.statusCode ?? 200;
        if (status >= 400) {
          lastStatus = status;
          final String failure = '$hostName: HTTP $status';
          if (!failures.contains(failure)) failures.add(failure);
          continue;
        }
        final Object? data = response.data;
        if (data is String && wildDreamHtmlLooksUsable(data)) {
          _wildDreamPreferredHost = host;
          return data;
        }
        final String failure = '$hostName: HTTP $status unreadable/wall page';
        if (!failures.contains(failure)) failures.add(failure);
      } on DioException catch (e) {
        if (e.type == DioExceptionType.cancel) rethrow;
        final int? status = e.response?.statusCode;
        final String failure = status != null
            ? '$hostName: HTTP $status'
            : '$hostName: ${e.message ?? e.type.name}';
        if (status != null) lastStatus = status;
        if (!failures.contains(failure)) failures.add(failure);
      }
    }
  }
  // §1144 (Okami, 2026-12-28 12:19 CST, PC): both Dio
  // hosts answered 403 with a saved website session, so
  // Home died as «refused this sign-in» even though guest
  // is complete and the embedded profile may still hold a
  // live session. Last leg: read the www page inside the
  // hidden web session (live cookies, real browser agent),
  // like FurAffinity/BOOTH. Session only ever on www.
  final WebsiteDocumentReader? reader = websiteDocumentReader;
  if (reader == null) {
    _logger.info(
      'WildDreamFeed leg=hidden outcome=no-reader '
      'signed=$signedIn status=$lastStatus',
    );
  } else {
    try {
      final Uri url = Uri.parse(
        '$wildDreamBaseUrl$path',
      ).replace(
        queryParameters: queryParameters?.map(
          (key, value) => MapEntry(key, '$value'),
        ),
      );
      // §1173: seed www only, same first-wins pair Dio
      // sends; unseeded this leg was born guest on PC.
      final Map<String, String> seed = signedIn
          ? hiddenSeedCookies({'cookie': cookie})
          : const {};
      final String html = await reader(
        host: wildDreamBaseUrl,
        url: url.toString(),
        seedCookies: seed,
      );
      if (wildDreamHtmlLooksUsable(html)) {
        _logger.info(
          'WildDreamFeed leg=hidden outcome=ok '
          'signed=$signedIn status=$lastStatus seeded=${seed.length}',
        );
        return html;
      }
      _logger.info(
        'WildDreamFeed leg=hidden outcome=unusable '
        'signed=$signedIn status=$lastStatus',
      );
    } on Object catch (error) {
      _logger.info(
        'WildDreamFeed leg=hidden '
        'outcome=${hiddenSessionFailureOutcome(error)} '
        'signed=$signedIn status=$lastStatus',
      );
    }
  }
  _logger.info(
    'WildDreamFeed leg=dio outcome=error signed=$signedIn '
    'status=$lastStatus failures=${failures.join(',')}',
  );
  throw WildDreamException(
    signedIn
        ? 'WildDream did not answer (${failures.join('; ')}). '
              'Your saved website session was not deleted; '
              'reconnect it in Edit account and try again.'
        : 'WildDream did not answer (${failures.join('; ')}). '
              'Check your connection and try again.',
    statusCode: lastStatus,
  );
}

/// [jar] with [setCookies] merged in (later pairs win, an
/// emptied pair drops out). §1022: the artwork page visit
/// before a walled toggle can rotate session/transport
/// cookies; the retry must carry what the site just set,
/// like the browser would. Values never logged.
String wildDreamMergeSetCookie(String jar, List<String> setCookies) {
  final Map<String, String> pairs = {};
  void add(String pair) {
    final int split = pair.indexOf('=');
    if (split <= 0) return;
    final String name = pair.substring(0, split).trim();
    final String value = pair.substring(split + 1).trim();
    if (name.isEmpty) return;
    if (value.isEmpty) {
      pairs.remove(name);
    } else {
      pairs[name] = value;
    }
  }

  for (final String pair in jar.split(';')) {
    add(pair);
  }
  for (final String header in setCookies) {
    add(header.split(';').first);
  }
  return pairs.entries.map((e) => '${e.key}=${e.value}').join('; ');
}

/// §1173: first occurrence wins, same pair the seeded
/// hidden leg sends (§1164) — duplicate host/domain
/// twins in the stored jar must not let Dio and the
/// hidden leg run different sessions.
String wildDreamDedupeCookie(String cookie) {
  final Map<String, String> pairs = {};
  for (final String pair in cookie.split(';')) {
    final int split = pair.indexOf('=');
    if (split <= 0) continue;
    final String name = pair.substring(0, split).trim();
    final String value = pair.substring(split + 1).trim();
    if (name.isNotEmpty && value.isNotEmpty) {
      pairs.putIfAbsent(name, () => value);
    }
  }
  return pairs.entries.map((e) => '${e.key}=${e.value}').join('; ');
}

/// §1173 hidden toggle script: standing on the artwork
/// page (referer), read the favorite button state first
/// when [desired] is known so a Dio leg that actually
/// landed never double-toggles, then fetch the site's
/// own ajax toggle with credentials. Only status and
/// the short answer text leave the page.
String wildDreamToggleHiddenScript({
  required String url,
  bool? desired,
}) {
  final String desiredJs = desired == null ? 'null' : '$desired';
  return '''
(function(){
  var desired = $desiredJs;
  // §1372: name signed= in the envelope (fav button or a
  // logout link) so the log tells a guest page (seed did
  // not land) from a signed page the toggle rejected.
  var btn = document.querySelector('[id^="favbutton_"]');
  var signed = !!btn ||
    !!document.querySelector('a[href*="logout"], a[href*="signout"]');
  function favState(root) {
    var b = root.querySelector('[id^="favbutton_"]');
    if (!b) return null;
    var oc = (b.getAttribute('onclick') || '').toLowerCase();
    var cls = (b.className || '').toLowerCase();
    var txt = (b.textContent || '').toLowerCase();
    return oc.indexOf('unfav') >= 0 ||
      cls.indexOf('btn-success') >= 0 ||
      txt.indexOf('favorited already') >= 0;
  }
  if (desired !== null && btn && favState(document) === desired) {
    post(JSON.stringify({
      status: 200, text: 'already', signed: signed, verified: true
    }));
    return;
  }
  // §1382: bound the fetch itself — a hung toggle
  // fetch never posted back and burned the whole
  // 25 s leg budget as failed-timeout with no
  // signed= evidence (Okami 2027-01-01 11:38 CST,
  // Android build §1352–§1375, §1372 compiled).
  var ctrl = new AbortController();
  var timer = setTimeout(function(){ ctrl.abort(); }, 8000);
  fetch(${jsonEncode(url)}, {
    credentials: 'include',
    signal: ctrl.signal,
    headers: {'X-Requested-With': 'XMLHttpRequest', 'Accept': '*/*'}
  }).then(function(r){
    clearTimeout(timer);
    return r.text().then(function(t){
      var text = t.trim().slice(0, 40);
      // §1390 (Okami 2027-01-01 14:07 CST, PC build
      // §1352–§1375): leg=hidden outcome=ok yet the
      // like errored for the user — the site's `1`
      // alone was trusted with no state proof, and
      // the log's status= was the walled Dio leg's
      // 403, not the envelope's. Re-read the artwork
      // page in-page and only call it ok when the
      // favorite button now reads the desired state.
      if (desired === null || text !== '1' || r.status >= 400) {
        post(JSON.stringify({
          status: r.status, text: text, signed: signed,
          verified: desired === null ? null : false
        }));
        return;
      }
      var ctrl2 = new AbortController();
      var timer2 = setTimeout(function(){ ctrl2.abort(); }, 8000);
      fetch(location.href, {
        credentials: 'include', signal: ctrl2.signal,
        headers: {'Accept': 'text/html'}
      }).then(function(r2){
        clearTimeout(timer2);
        return r2.text().then(function(html){
          var doc = new DOMParser().parseFromString(html, 'text/html');
          post(JSON.stringify({
            status: r.status, text: text, signed: signed,
            verified: favState(doc) === desired,
            verifyStatus: r2.status
          }));
        });
      }).catch(function(e2){
        clearTimeout(timer2);
        post(JSON.stringify({
          status: r.status, text: text, signed: signed,
          verified: false, verifyStatus: 0
        }));
      });
    });
  }).catch(function(e){
    clearTimeout(timer);
    post(JSON.stringify({status: 0, text: 'fetch-error', signed: signed}));
  });
})();
''';
}

/// Outcome of the hidden toggle envelope: the site's
/// own `1` confirms only with the desired state
/// verified on a re-read page (§1390 false ok on PC);
/// already-in-state is verified by construction.
/// Watch (desired unknown, verified null) keeps `1`.
String wildDreamToggleHiddenOutcome(String envelope) {
  try {
    final Object? decoded = jsonDecode(envelope);
    if (decoded is Map) {
      final int status = (decoded['status'] as num?)?.toInt() ?? 0;
      final String text = '${decoded['text'] ?? ''}'.trim();
      if (status < 400 && text == 'already') return 'already';
      if (status < 400 && text == '1') {
        return decoded['verified'] == false
            ? 'failed-verify'
            : 'ok';
      }
      return status > 0 ? 'failed-status-$status' : 'unconfirmed';
    }
  } on Object {
    // fall through
  }
  return 'unconfirmed';
}

/// §1390: envelope fields for the leg log — the
/// hidden leg's own status/verified, never values.
({int status, bool? verified, int verifyStatus})
wildDreamToggleHiddenEnvelope(String envelope) {
  try {
    final Object? decoded = jsonDecode(envelope);
    if (decoded is Map) {
      return (
        status: (decoded['status'] as num?)?.toInt() ?? 0,
        verified: decoded['verified'] is bool
            ? decoded['verified'] as bool
            : null,
        verifyStatus: (decoded['verifyStatus'] as num?)?.toInt() ?? -1,
      );
    }
  } on Object {
    // fall through
  }
  return (status: 0, verified: null, verifyStatus: -1);
}

/// §1372: whether the hidden toggle page looked signed
/// in (fav button / logout link), for the leg log only.
bool wildDreamToggleHiddenSigned(String envelope) {
  try {
    final Object? decoded = jsonDecode(envelope);
    if (decoded is Map) return decoded['signed'] == true;
  } on Object {
    // fall through
  }
  return false;
}

/// §1022 shared toggle leg for favorite/watch: full jar,
/// then session-only jar, then — still walled — one visit
/// to the page the toggle belongs to (referer, browser
/// navigation shape, session cookie www-only) merging any
/// Set-Cookie rotation, and a last toggle try. The heart
/// only ever confirms on the site's own `1`; no local like.
Future<({int status, bool ok})> _wildDreamToggle(
  Dio dio, {
  required String url,
  required int id,
  required String referer,
  required String cookieInput,
  required String leg,
  bool? desired,
  CancelToken? cancelToken,
}) async {
  final String cookie = wildDreamDedupeCookie(cookieInput);
  final String stripped = wildDreamSessionOnlyCookie(cookie);
  final List<String> jars = [
    cookie,
    if (stripped.isNotEmpty && stripped != cookie) stripped,
  ];
  int status = 0;
  Future<bool> attempt(String jar) async {
    final Response response = await dio.get(
      url,
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.plain,
        validateStatus: (status) => status != null && status < 500,
        headers: {
          ..._wildDreamAjaxHeaders(id, referer: referer),
          'cookie': jar,
        },
      ),
    );
    status = response.statusCode ?? 200;
    return status < 400 && (response.data?.toString().trim() ?? '') == '1';
  }

  try {
    for (final String jar in jars) {
      if (await attempt(jar)) {
        _logger.info('$leg leg outcome=ok status=$status');
        return (status: status, ok: true);
      }
    }
    // Walled (403 on the phone): visit the artwork/user
    // page first, as the browser does before the ajax
    // toggle, and retry with the rotated jar.
    final Response warm = await dio.get(
      referer,
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.plain,
        validateStatus: (status) => status != null && status < 500,
        headers: {
          ..._wildDreamNavHeaders(wildDreamBaseUrl),
          'Referer': '$wildDreamBaseUrl/',
          'cookie': jars.last,
        },
      ),
    );
    final List<String> setCookies = warm.headers.map['set-cookie'] ?? const [];
    final String merged = wildDreamMergeSetCookie(jars.last, setCookies);
    final String mergedStripped = wildDreamSessionOnlyCookie(merged);
    for (final String jar in [
      merged,
      if (mergedStripped.isNotEmpty && mergedStripped != merged) mergedStripped,
    ]) {
      if (await attempt(jar)) {
        _logger.info(
          '$leg leg outcome=warm-ok status=$status '
          'rotated=${setCookies.isNotEmpty}',
        );
        return (status: status, ok: true);
      }
    }
  } on DioException catch (e) {
    if (e.type == DioExceptionType.cancel) rethrow;
    _logger.info('$leg leg outcome=error status=${e.response?.statusCode}');
    throw WildDreamException(
      'WildDream did not answer the toggle '
      '(${e.message ?? e.type.name}). '
      'Check your connection and try again.',
      statusCode: e.response?.statusCode,
    );
  }
  // §1173 (Okami, 2026-12-29 23:42 CST, PC): Dio
  // toggle walled 403 even after warm visit; the like
  // never had a hidden leg. Retry once inside the
  // seeded hidden web session on www, like Itaku §1143.
  final WebsitePageScriptRunner? runner = websitePageScriptRunner;
  if (runner == null) {
    _logger.info('$leg leg=hidden outcome=no-runner status=$status');
  } else {
    {
      final Map<String, String> seed = hiddenSeedCookies({
        'cookie': cookie,
      });
      // §1372 (Okami 2027-01-01 10:42 CST, Android build
      // §1344–§1351): like leg=hidden failed-unsupported
      // status=403 — same class as Tumblr §1365: the
      // hidden WebView only mounted for a hand-kept host
      // list plus some modes, WildDream in Gallery was
      // in neither, so the runner threw "website helper
      // is not running" and the §1173 hidden leg never
      // existed on Android. §1365 mounts it always on
      // mobile (local, uncompiled). Extra honest leg:
      // the caller abandoned this leg at 25 s while the
      // executor default ran 40 s in the serial queue
      // (class §1306/§1354) — name the budget to the
      // executor and wait budget + queue slack.
      // §1382: one warm retry after failed-timeout
      // only (class §1300/§1354/§1380) — the page is
      // already standing, so attempt 1 reuses it
      // instead of re-navigating cold. A toggle that
      // answered is never re-posted; if attempt 0
      // landed but its answer was lost, the script's
      // desired-state check answers 'already'.
      for (int attempt = 0; attempt < 2; attempt++) {
        final Stopwatch watch = Stopwatch()..start();
        try {
          final String envelope = await runner(
            pageUrl: referer,
            script: wildDreamToggleHiddenScript(url: url, desired: desired),
            waitForLoad: true,
            timeout: const Duration(seconds: 25),
            seedCookies: seed,
          ).timeout(const Duration(seconds: 40));
          final String outcome = wildDreamToggleHiddenOutcome(envelope);
          final env = wildDreamToggleHiddenEnvelope(envelope);
          _logger.info(
            '$leg leg=hidden outcome=$outcome dioStatus=$status '
            'hiddenStatus=${env.status} verified=${env.verified} '
            'verifyStatus=${env.verifyStatus} desired=$desired '
            'signed=${wildDreamToggleHiddenSigned(envelope)} '
            'seeded=${seed.length} attempt=$attempt '
            'ms=${watch.elapsedMilliseconds}',
          );
          if (outcome == 'ok' || outcome == 'already') {
            return (status: 200, ok: true);
          }
          break;
        } on Object catch (error) {
          final String outcome = hiddenSessionFailureOutcome(error);
          _logger.info(
            '$leg leg=hidden outcome=$outcome status=$status '
            'seeded=${seed.length} attempt=$attempt '
            'ms=${watch.elapsedMilliseconds}',
          );
          if (outcome != 'failed-timeout' || attempt == 1) break;
        }
      }
    }
  }
  _logger.info('$leg leg outcome=unconfirmed status=$status');
  return (status: status, ok: false);
}

/// Adds/removes a WildDream favorite through the site's own
/// toggle (`GET /art/artwork/addfav/artworkid/<id>` /
/// `deletefav/artworkid/<id>`, HAR 2026-12-11), which answers
/// the text `1` on success, sent in the HAR's ajax shape
/// from the artwork page. www only — the session [cookie]
/// never travels to the mirror, so there is no fallback host
/// for a write; a walled first try retries once with the
/// transport/clearance cookies stripped. Anything but `1`
/// after that (a login page, a wall, an error status) is a
/// readable [WildDreamException] asking to reconnect.
Future<void> wildDreamSetFavorite(
  Dio dio, {
  required int id,
  required bool favorite,
  required String cookie,
  CancelToken? cancelToken,
}) async {
  final String action = favorite ? 'addfav' : 'deletefav';
  final ({int status, bool ok}) result = await _wildDreamToggle(
    dio,
    url: '$wildDreamBaseUrl/art/artwork/$action/artworkid/$id',
    id: id,
    referer: wildDreamPostUrl(id),
    cookieInput: cookie,
    leg: 'WildDreamLike',
    desired: favorite,
    cancelToken: cancelToken,
  );
  if (result.ok) return;
  final int status = result.status;
  throw WildDreamException(
    'WildDream did not ${favorite ? 'favorite' : 'unfavorite'} '
    'that post (HTTP $status). The website session may have '
    'expired — reconnect it in Edit account and try again.',
    statusCode: status,
  );
}

/// Watch/unwatch a WildDream artist through the site's own
/// toggle (`GET /art/userpage/addwatch/userid/<id>` /
/// `deletewatch/userid/<id>`, §339 HAR 2026-12-14), answering
/// the text `1` on success. www only with the website
/// [cookie]; a walled first try retries once with transport
/// cookies stripped, like the favorite toggle.
Future<void> wildDreamSetWatch(
  Dio dio, {
  required int userId,
  required bool watch,
  required String cookie,
  String? username,
  CancelToken? cancelToken,
}) async {
  final String action = watch ? 'addwatch' : 'deletewatch';
  final ({int status, bool ok}) result = await _wildDreamToggle(
    dio,
    url: '$wildDreamBaseUrl/art/userpage/$action/userid/$userId',
    id: userId,
    referer: username == null
        ? '$wildDreamBaseUrl/'
        : wildDreamUserUrl(username),
    cookieInput: cookie,
    leg: 'WildDreamWatch',
    cancelToken: cancelToken,
  );
  if (result.ok) return;
  final int status = result.status;
  throw WildDreamException(
    'WildDream did not ${watch ? 'watch' : 'unwatch'} that '
    'artist (HTTP $status). The website session may have '
    'expired — reconnect it in Edit account and try again.',
    statusCode: status,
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
