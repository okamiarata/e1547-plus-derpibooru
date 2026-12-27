/// BatCave (§1011, Okami 2026-12-25 14:00 CST HARs:
/// «has de batcave»): western comics reader,
/// Manga/Series only. HAR proves guest reads
/// (`is_logged:false` in the reader): Home
/// `/comix/page/N/`, Hot `/watched/`, Characters
/// `/characters/page/N/` + `/character/<id>-<slug>/`,
/// comic `/<id>-<slug>.html` with chapter links
/// `/reader/<newsId>/<chapterId>`, reader
/// `window.__DATA__` with signed page images, and
/// `/random/` redirecting to a comic. Search is the
/// site quicksearch form (`do=search`,
/// `subaction=search`, `story=<text>`). Optional
/// website session (site has login/favourites), no
/// API key invented, no local like (Bookmarks),
/// read-only. Mixed catalogue: rating from adult
/// signals, safe comics stay; hard minor block
/// (§998 mixed) in list, detail and reader.
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

final _logger = Logger('BatCave');

const String batCaveBaseUrl = 'https://batcave.biz';

class BatCaveException implements Exception {
  const BatCaveException(this.message);
  final String message;
  @override
  String toString() => message;
}

int batCaveId(String key) {
  int hash = 0x811c9dc5;
  for (final int unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash == 0 ? 1 : hash;
}

/// Registry key: `comic:<id>-<slug>`,
/// `chapter:<newsId>/<chapterId>` or
/// `page:<newsId>/<chapterId>/<n>`.
final Map<int, String> _keyById = {};
final Map<int, Post> _knownPosts = {};

void registerBatCavePost(Post post, String key) {
  _keyById[post.id] = key;
  _knownPosts[post.id] = post;
}

String? batCaveKeyForId(int id) => _keyById[id];
Post? batCaveKnownPost(int id) => _knownPosts[id];

String _tag(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

String? _imgUrl(Element img) {
  for (final String attr in ['data-src', 'data-lazy-src', 'src']) {
    final String? value = img.attributes[attr]?.trim();
    if (value != null && value.isNotEmpty && !value.startsWith('data:')) {
      return Uri.parse(batCaveBaseUrl).resolve(value).toString();
    }
  }
  return null;
}

bool _isCover(String url) {
  final String lower = url.toLowerCase();
  return (lower.contains('/uploads/mini/') ||
          lower.contains('/uploads/posts/')) &&
      RegExp(r'\.(jpe?g|png|webp|gif|avif)(\?|$)').hasMatch(lower);
}

/// Mixed catalogue rating: adult signals rate e,
/// mature/nsfw q, everything else safe so safe
/// western comics stay visible with NSFW off.
Rating batCaveRating(Iterable<String> signals) {
  final String text = signals.join(' ').toLowerCase();
  if (RegExp(
    r'\b(hentai|porn|erotica|explicit|adult only|18\+)\b',
  ).hasMatch(text)) {
    return Rating.e;
  }
  if (RegExp(r'\b(mature|nsfw|adult|erotic)\b').hasMatch(text)) {
    return Rating.q;
  }
  return Rating.s;
}

Post _comicPost({
  required int newsId,
  required String slug,
  required String title,
  String? cover,
  List<String> tags = const [],
  String? artist,
  String description = '',
  List<int> children = const [],
}) {
  final Post post = Post(
    id: newsId,
    file: cover,
    sample: cover,
    preview: cover,
    width: 0,
    height: 0,
    ext: 'jpg',
    size: 0,
    variants: null,
    tags: {
      'general': [for (final String t in tags) _tag(t)],
      if (artist != null && artist.isNotEmpty) 'artist': [_tag(artist)],
    },
    uploaderId: 0,
    uploaderName: artist,
    createdAt: DateTime.fromMillisecondsSinceEpoch(0),
    updatedAt: null,
    score: 0,
    vote: null,
    isDeleted: false,
    rating: batCaveRating([title, ...tags]),
    favCount: 0,
    isFavorited: false,
    commentCount: 0,
    description: description.isEmpty ? title : '$title\n$description',
    sources: ['$batCaveBaseUrl/$newsId-$slug.html'],
    pools: [newsId],
    relationships: Relationships(
      parentId: null,
      hasChildren: children.isNotEmpty,
      hasActiveChildren: children.isNotEmpty,
      children: children,
    ),
  );
  registerBatCavePost(post, 'comic:$newsId-$slug');
  return post;
}

bool _prohibited(Post post) =>
    postIsProhibited(host: batCaveBaseUrl, post: post);

final RegExp _comicHref = RegExp(r'^/(\d+)-([a-z0-9][a-z0-9-]*)\.html$');

/// Comic cards from a listing (home/hot/search/
/// character): `/<id>-<slug>.html` anchors carrying
/// a cover. Chrome, characters and avatars are
/// never cards.
List<Post> parseBatCaveList(String html) {
  final Document doc = parse(html);
  final Map<int, Post> byId = {};
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final String? href = a.attributes['href'];
    if (href == null) continue;
    final Uri uri = Uri.parse(batCaveBaseUrl).resolve(href);
    if (!isBatCaveHost(uri.host)) continue;
    final RegExpMatch? match = _comicHref.firstMatch(uri.path);
    if (match == null) continue;
    final Element? img = a.querySelector('img');
    final String? cover = img == null ? null : _imgUrl(img);
    if (cover == null || !_isCover(cover)) continue;
    String title =
        img?.attributes['alt']?.trim() ??
        a.attributes['title']?.trim() ??
        a.text.trim().split('\n').first.trim();
    if (title.isEmpty) title = match.group(2)!.replaceAll('-', ' ');
    final Post post = _comicPost(
      newsId: int.parse(match.group(1)!),
      slug: match.group(2)!,
      title: title,
      cover: cover,
    );
    if (_prohibited(post)) continue;
    byId.putIfAbsent(post.id, () => post);
  }
  return byId.values.toList();
}

/// Characters A–Z first page for Categories:
/// `/character/<id>-<slug>/` with its portrait.
List<({String name, String query})> parseBatCaveCharacters(String html) {
  final Document doc = parse(html);
  final Map<String, String> byQuery = {};
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final String? href = a.attributes['href'];
    if (href == null) continue;
    final Uri uri = Uri.parse(batCaveBaseUrl).resolve(href);
    final RegExpMatch? match = RegExp(
      r'^/character/(\d+-[a-z0-9-]+)/$',
    ).firstMatch(uri.path);
    if (match == null) continue;
    final Element? img = a.querySelector('img');
    String name =
        img?.attributes['alt']?.trim() ??
        a.attributes['title']?.trim() ??
        a.text.trim().split('\n').first.trim();
    if (name.isEmpty) {
      name = match.group(1)!.split('-').skip(1).join(' ');
    }
    byQuery.putIfAbsent('character:${match.group(1)}', () => name);
  }
  return [
    for (final MapEntry<String, String> e in byQuery.entries)
      (name: e.value, query: e.key),
  ];
}

Post _chapterPost({
  required int newsId,
  required int chapterId,
  required String title,
  String? cover,
  List<String> tags = const [],
  String? artist,
  List<int> children = const [],
}) {
  final Post post = Post(
    id: batCaveId('chapter:$newsId/$chapterId'),
    file: cover,
    sample: cover,
    preview: cover,
    width: 0,
    height: 0,
    ext: 'jpg',
    size: 0,
    variants: null,
    tags: {
      'general': [for (final String t in tags) _tag(t)],
      if (artist != null && artist.isNotEmpty) 'artist': [_tag(artist)],
    },
    uploaderId: 0,
    uploaderName: artist,
    createdAt: DateTime.fromMillisecondsSinceEpoch(0),
    updatedAt: null,
    score: 0,
    vote: null,
    isDeleted: false,
    rating: batCaveRating([title, ...tags]),
    favCount: 0,
    isFavorited: false,
    commentCount: 0,
    description: title,
    sources: ['$batCaveBaseUrl/reader/$newsId/$chapterId'],
    pools: [newsId],
    relationships: Relationships(
      parentId: newsId,
      hasChildren: children.isNotEmpty,
      hasActiveChildren: children.isNotEmpty,
      children: children,
    ),
  );
  registerBatCavePost(post, 'chapter:$newsId/$chapterId');
  return post;
}

/// Detail: title, cover, publisher/writer/artist/
/// year/characters as tags, chapters in reading
/// order (site lists newest first; Start Reading
/// duplicate dropped).
({Post post, List<Post> chapters}) parseBatCaveDetail(
  String html,
  int newsId,
  String slug,
) {
  final Document doc = parse(html);
  final String title =
      doc.querySelector('h1')?.text.trim() ??
      doc
          .querySelector('meta[property="og:title"]')
          ?.attributes['content']
          ?.replaceAll(RegExp(r'\s*[—-].*$'), '')
          .trim() ??
      slug.replaceAll('-', ' ');
  final String? ogImage = doc
      .querySelector('meta[property="og:image"]')
      ?.attributes['content']
      ?.trim();
  final String? cover = ogImage == null
      ? null
      : Uri.parse(batCaveBaseUrl).resolve(ogImage).toString();
  final List<String> tags = [];
  String? artist;
  final Map<int, String> chapterTitles = {};
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final String href = a.attributes['href'] ?? '';
    final Uri uri = Uri.parse(batCaveBaseUrl).resolve(href);
    if (!isBatCaveHost(uri.host)) continue;
    final RegExpMatch? reader = RegExp(
      r'^/reader/(\d+)/(\d+)$',
    ).firstMatch(uri.path);
    if (reader != null && int.parse(reader.group(1)!) == newsId) {
      final String label = a.text.trim();
      if (label.isNotEmpty && !label.contains('Start Reading')) {
        chapterTitles.putIfAbsent(int.parse(reader.group(2)!), () => label);
      }
      continue;
    }
    if (uri.path.startsWith('/ComicList/')) {
      final String label = a.text.trim();
      if (label.isNotEmpty && !tags.contains(label)) tags.add(label);
      if (uri.path.contains('a=') && label.isNotEmpty) artist ??= label;
    }
    final RegExpMatch? character = RegExp(
      r'^/character/\d+-([a-z0-9-]+)/$',
    ).firstMatch(uri.path);
    if (character != null) {
      final String label = a.text.trim().isEmpty
          ? character.group(1)!.replaceAll('-', ' ')
          : a.text.trim();
      if (!tags.contains(label)) tags.add(label);
    }
  }
  // Site lists chapters newest first; reading order
  // is the reverse.
  final List<Post> chapters = [
    for (final MapEntry<int, String> e
        in chapterTitles.entries.toList().reversed)
      _chapterPost(
        newsId: newsId,
        chapterId: e.key,
        title: e.value,
        cover: cover,
        tags: tags,
        artist: artist,
      ),
  ];
  final Post post = _comicPost(
    newsId: newsId,
    slug: slug,
    title: title,
    cover: cover,
    tags: tags,
    artist: artist,
    children: [for (final Post c in chapters) c.id],
  );
  return (post: post, chapters: chapters);
}

/// Reader `window.__DATA__`: signed page images in
/// order, chapter list, post title/poster.
({List<Post> pages, String title}) parseBatCaveReader(
  String html, {
  required int newsId,
  required int chapterId,
  List<String> tags = const [],
  String? artist,
  String? cover,
}) {
  final int start = html.indexOf('window.__DATA__');
  Map<String, dynamic> data = const {};
  if (start >= 0) {
    final int brace = html.indexOf('{', start);
    if (brace >= 0) {
      int depth = 0;
      bool inString = false;
      bool escaped = false;
      for (int i = brace; i < html.length; i++) {
        final String c = html[i];
        if (inString) {
          if (escaped) {
            escaped = false;
          } else if (c == r'\') {
            escaped = true;
          } else if (c == '"') {
            inString = false;
          }
        } else if (c == '"') {
          inString = true;
        } else if (c == '{') {
          depth++;
        } else if (c == '}') {
          depth--;
          if (depth == 0) {
            try {
              data =
                  jsonDecode(html.substring(brace, i + 1))
                      as Map<String, dynamic>;
            } on Object catch (_) {
              data = const {};
            }
            break;
          }
        }
      }
    }
  }
  final String title =
      (data['post_title'] as String?)?.trim().isNotEmpty == true
      ? (data['post_title'] as String).trim()
      : 'BatCave';
  final List<String> images = [
    for (final Object? image in (data['images'] as List?) ?? const [])
      if (image is String && image.isNotEmpty) image,
  ];
  final int chapterPostId = batCaveId('chapter:$newsId/$chapterId');
  final List<Post> pages = [
    for (int i = 0; i < images.length; i++)
      Post(
        id: batCaveId('page:$newsId/$chapterId/${i + 1}'),
        file: images[i],
        sample: images[i],
        preview: images[i],
        width: 0,
        height: 0,
        ext: 'jpg',
        size: 0,
        variants: null,
        tags: {
          'general': [for (final String t in tags) _tag(t)],
          if (artist != null) 'artist': [_tag(artist)],
        },
        uploaderId: 0,
        uploaderName: artist,
        createdAt: DateTime.fromMillisecondsSinceEpoch(0),
        updatedAt: null,
        score: 0,
        vote: null,
        isDeleted: false,
        rating: batCaveRating([title, ...tags]),
        favCount: 0,
        isFavorited: false,
        commentCount: 0,
        description: '$title — página ${i + 1}',
        sources: ['$batCaveBaseUrl/reader/$newsId/$chapterId'],
        pools: [newsId],
        relationships: Relationships(
          parentId: chapterPostId,
          hasChildren: false,
          hasActiveChildren: false,
          children: const [],
        ),
      ),
  ];
  for (int i = 0; i < pages.length; i++) {
    registerBatCavePost(pages[i], 'page:$newsId/$chapterId/${i + 1}');
  }
  return (pages: pages, title: title);
}

bool _looksLikeWall(String html) {
  final String lower = html.toLowerCase();
  return lower.contains('just a moment') ||
      lower.contains('cf-challenge') ||
      lower.contains('checking your browser') ||
      lower.contains('attention required');
}

Future<String> _fetchHtml(
  Dio dio,
  String url, {
  CancelToken? cancelToken,
}) async {
  try {
    final Response<dynamic> response = await dio.get<dynamic>(
      url,
      options: Options(responseType: ResponseType.plain),
      cancelToken: cancelToken,
    );
    final String html = response.data?.toString() ?? '';
    if (_looksLikeWall(html)) {
      _logger.info('BatCave leg outcome=wall');
      throw const BatCaveException(
        'BatCave respondió con comprobación de '
        'Cloudflare. Reconecta la sesión web en Editar '
        'cuenta y confirma con la palomita, luego '
        'reintenta.',
      );
    }
    return html;
  } on DioException catch (e) {
    _logger.info('BatCave leg outcome=error status=${e.response?.statusCode}');
    if (e.response?.statusCode == 403 || e.response?.statusCode == 503) {
      throw const BatCaveException(
        'BatCave respondió con comprobación de '
        'Cloudflare. Reconecta la sesión web en Editar '
        'cuenta y confirma con la palomita, luego '
        'reintenta.',
      );
    }
    rethrow;
  }
}

/// Listing route: empty = Home `/comix/`,
/// `order:score` = Hot `/watched/` (page 1 only,
/// pagination unproven), `character:<id>-<slug>`,
/// `publisher:<id>`/`writer:<name>`/`artist:<name>`/
/// `year:<yyyy>` via proven `/ComicList/` links.
/// Plain text is the quicksearch form, not a route.
String? batCaveListUrl(String tags, int page) {
  final List<String> words = tags
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  final bool hot = words.any((w) => w.toLowerCase() == 'order:rank' ||
        w.toLowerCase() == 'order:score');
  final List<String> rest = [
    for (final String w in words)
      if (!w.toLowerCase().startsWith('order:')) w,
  ];
  if (rest.isEmpty) {
    if (hot) return page <= 1 ? '$batCaveBaseUrl/watched/' : null;
    return page <= 1
        ? '$batCaveBaseUrl/comix/'
        : '$batCaveBaseUrl/comix/page/$page/';
  }
  if (rest.length == 1 && rest.first.contains(':')) {
    final int colon = rest.first.indexOf(':');
    final String key = rest.first.substring(0, colon).toLowerCase();
    final String value = rest.first.substring(colon + 1);
    switch (key) {
      case 'character':
        return page <= 1 ? '$batCaveBaseUrl/character/$value/' : null;
      case 'publisher':
        return page <= 1 ? '$batCaveBaseUrl/ComicList/p=$value/' : null;
      case 'writer':
        return page <= 1
            ? '$batCaveBaseUrl/ComicList/w=${Uri.encodeComponent(value.replaceAll('_', ' '))}/'
            : null;
      case 'artist':
        return page <= 1
            ? '$batCaveBaseUrl/ComicList/a=${Uri.encodeComponent(value.replaceAll('_', ' '))}/'
            : null;
      case 'year':
        return page <= 1 ? '$batCaveBaseUrl/ComicList/y=$value/' : null;
    }
  }
  return null;
}

Future<List<Post>> batCaveSearch(
  Dio dio, {
  String tags = '',
  int page = 1,
  CancelToken? cancelToken,
}) async {
  final String? url = batCaveListUrl(tags, page);
  final String html;
  if (url != null) {
    html = await _fetchHtml(dio, url, cancelToken: cancelToken);
  } else if (page > 1) {
    _logger.info('BatCave leg outcome=end page=$page posts=0');
    return const [];
  } else {
    // Quicksearch form proven by HAR; no action
    // attribute, so it posts to the site root.
    final String text = tags
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => !w.toLowerCase().startsWith('order:'))
        .join(' ')
        .replaceAll('_', ' ');
    try {
      final Response<dynamic> response = await dio.post<dynamic>(
        '$batCaveBaseUrl/',
        data: {'do': 'search', 'subaction': 'search', 'story': text},
        options: Options(
          responseType: ResponseType.plain,
          contentType: Headers.formUrlEncodedContentType,
        ),
        cancelToken: cancelToken,
      );
      html = response.data?.toString() ?? '';
    } on DioException catch (e) {
      _logger.info(
        'BatCave leg outcome=error status=${e.response?.statusCode}',
      );
      rethrow;
    }
  }
  final List<Post> posts = parseBatCaveList(html);
  _logger.info(
    'BatCave leg outcome=${posts.isEmpty ? 'empty' : 'ok'} '
    'page=$page posts=${posts.length}',
  );
  return posts;
}

Future<List<({String name, String query})>> batCaveCharacters(
  Dio dio, {
  CancelToken? cancelToken,
}) async {
  final String html = await _fetchHtml(
    dio,
    '$batCaveBaseUrl/characters/',
    cancelToken: cancelToken,
  );
  final characters = parseBatCaveCharacters(html);
  _logger.info('BatCave leg outcome=characters posts=${characters.length}');
  return characters;
}

Future<({Post post, List<Post> chapters})> batCaveDetail(
  Dio dio,
  int newsId,
  String slug, {
  CancelToken? cancelToken,
}) async {
  final String html = await _fetchHtml(
    dio,
    '$batCaveBaseUrl/$newsId-$slug.html',
    cancelToken: cancelToken,
  );
  final detail = parseBatCaveDetail(html, newsId, slug);
  if (_prohibited(detail.post)) {
    throw UnsupportedError(prohibitedContentMessage);
  }
  _logger.info('BatCave leg outcome=detail chapters=${detail.chapters.length}');
  return detail;
}

/// Chapter with its reader pages as children.
Future<({Post post, List<Post> pages})> batCaveChapter(
  Dio dio,
  int newsId,
  int chapterId, {
  CancelToken? cancelToken,
}) async {
  final Post? known = batCaveKnownPost(batCaveId('chapter:$newsId/$chapterId'));
  final String html = await _fetchHtml(
    dio,
    '$batCaveBaseUrl/reader/$newsId/$chapterId',
    cancelToken: cancelToken,
  );
  final reader = parseBatCaveReader(
    html,
    newsId: newsId,
    chapterId: chapterId,
    tags: known?.allTags.toList() ?? const [],
    artist: known?.uploaderName,
    cover: known?.preview,
  );
  final Post post = _chapterPost(
    newsId: newsId,
    chapterId: chapterId,
    title: known?.description ?? reader.title,
    cover: known?.preview,
    tags: known?.allTags.toList() ?? const [],
    artist: known?.uploaderName,
    children: [for (final Post p in reader.pages) p.id],
  );
  if (_prohibited(post)) {
    throw UnsupportedError(prohibitedContentMessage);
  }
  _logger.info('BatCave leg outcome=reader pages=${reader.pages.length}');
  return (post: post, pages: reader.pages);
}

/// Random comic: `/random/` redirects to a detail.
Future<Post> batCaveRandom(Dio dio, {CancelToken? cancelToken}) async {
  final String html = await _fetchHtml(
    dio,
    '$batCaveBaseUrl/random/',
    cancelToken: cancelToken,
  );
  final RegExpMatch? canonical = RegExp(
    r'batcave\.biz/(\d+)-([a-z0-9-]+)\.html',
  ).firstMatch(html);
  if (canonical == null) {
    throw const BatCaveException(
      'BatCave no respondió un cómic al azar. Reintenta.',
    );
  }
  final detail = await batCaveDetail(
    dio,
    int.parse(canonical.group(1)!),
    canonical.group(2)!,
    cancelToken: cancelToken,
  );
  return detail.post;
}
