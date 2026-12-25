/// HentaiDB (§996, Okami 2026-12-24 19:29 CST: «Y ve
/// como meter hentaidb y a otra que empezaba con t,
/// tomhentai creo»). One host, two faces that never mix:
/// Manga/Series reads only book/gallery cards, Streaming
/// lists only video/episode cards; a card with no clear
/// face signal shows in neither. Guest only — the domain
/// is new (registered 2026-09) with low trust signals, so
/// no password, account or website session is ever asked
/// for or offered, and no API key is invented. Bookmarks,
/// never a local like. NSFW always, hard prohibited block
/// in every surface. Routes are unverified from the VM
/// (domain blocked for fetch), so reads parse the guest
/// home/detail HTML by content signals and a wall or an
/// empty face answers honestly asking for a sanitized
/// HAR, never fake cards.
library;

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

final _logger = Logger('HentaiDb');

const String hentaiDbBaseUrl = 'https://hentaidb.xyz';

class HentaiDbException implements Exception {
  const HentaiDbException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The two faces of the host. A card belongs to exactly
/// one face or to none; the faces never share a listing.
enum HentaiDbFace { manga, video }

/// Stable positive id from a path key (FNV-1a), registry
/// resolves it back within the run.
int hentaiDbId(String key) {
  int hash = 0x811c9dc5;
  for (final int unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash == 0 ? 1 : hash;
}

final Map<int, String> _pathById = {};
final Map<int, Post> _knownPosts = {};

void registerHentaiDbPost(Post post, String path) {
  _pathById[post.id] = path;
  _knownPosts[post.id] = post;
}

String? hentaiDbPathForId(int id) => _pathById[id];
Post? hentaiDbKnownPost(int id) => _knownPosts[id];

const Set<String> _reservedSegments = {
  'login',
  'register',
  'signup',
  'sign-in',
  'account',
  'profile',
  'settings',
  'search',
  'tag',
  'tags',
  'genre',
  'genres',
  'category',
  'categories',
  'artist',
  'artists',
  'random',
  'comments',
  'download',
  'dmca',
  'privacy',
  'terms',
  'about',
  'contact',
  'page',
};

const Set<String> _videoSegments = {
  'watch',
  'video',
  'videos',
  'episode',
  'episodes',
  'stream',
  'hentai',
  'ova',
  'ovas',
};

const Set<String> _mangaSegments = {
  'manga',
  'doujinshi',
  'gallery',
  'galleries',
  'book',
  'books',
  'read',
  'reader',
  'comic',
  'comics',
  'chapter',
  'chapters',
};

/// Face of a card from its path and visible text signals:
/// a duration/episode signal is video, a pages/chapter
/// signal is manga, path segments decide next, and no
/// signal means no face (shown nowhere, never guessed).
HentaiDbFace? hentaiDbFaceFor(String path, String text) {
  final List<String> seg = path
      .split('/')
      .where((s) => s.isNotEmpty)
      .map((s) => s.toLowerCase())
      .toList();
  if (seg.isEmpty || _reservedSegments.contains(seg.first)) return null;
  final String lower = text.toLowerCase();
  final bool videoText =
      RegExp(r'\b\d{1,2}:\d{2}(:\d{2})?\b').hasMatch(lower) ||
      lower.contains('episode') ||
      lower.contains('episodio') ||
      lower.contains('subtitled') ||
      lower.contains('subtitulado');
  final bool mangaText =
      RegExp(r'\b\d+\s*(pages?|páginas?|paginas?)\b').hasMatch(lower) ||
      lower.contains('chapter') ||
      lower.contains('capítulo') ||
      lower.contains('capitulo') ||
      lower.contains('doujinshi');
  if (videoText && !mangaText) return HentaiDbFace.video;
  if (mangaText && !videoText) return HentaiDbFace.manga;
  if (seg.any(_videoSegments.contains)) return HentaiDbFace.video;
  if (seg.any(_mangaSegments.contains)) return HentaiDbFace.manga;
  return null;
}

String _tag(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

String? _imgUrl(Element img) {
  for (final String attr in ['data-src', 'data-lazy-src', 'src']) {
    final String? value = img.attributes[attr]?.trim();
    if (value != null && value.isNotEmpty && !value.startsWith('data:')) {
      return Uri.parse(hentaiDbBaseUrl).resolve(value).toString();
    }
  }
  final String? srcset = img.attributes['srcset'];
  if (srcset != null && srcset.trim().isNotEmpty) {
    final String first = srcset.split(',').first.trim().split(' ').first;
    if (first.isNotEmpty) {
      return Uri.parse(hentaiDbBaseUrl).resolve(first).toString();
    }
  }
  return null;
}

bool _isContentImage(String url) {
  final String lower = url.toLowerCase();
  if (lower.contains('logo') ||
      lower.contains('avatar') ||
      lower.contains('banner') ||
      lower.contains('/ads/') ||
      lower.contains('gravatar')) {
    return false;
  }
  return RegExp(r'\.(jpe?g|png|webp|gif|avif)(\?|$)').hasMatch(lower);
}

Post _bookPost({
  required String path,
  required String title,
  String? cover,
  List<String> tags = const [],
  String? artist,
  List<int> children = const [],
}) {
  final int id = hentaiDbId('book:$path');
  final Post post = Post(
    id: id,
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
    rating: Rating.e,
    favCount: 0,
    isFavorited: false,
    commentCount: 0,
    description: title,
    sources: ['$hentaiDbBaseUrl$path'],
    pools: [id],
    relationships: Relationships(
      parentId: null,
      hasChildren: children.isNotEmpty,
      hasActiveChildren: children.isNotEmpty,
      children: children,
    ),
  );
  registerHentaiDbPost(post, path);
  return post;
}

bool _prohibited(Post post) =>
    postIsProhibited(host: hentaiDbBaseUrl, post: post);

/// One parsed card of either face.
typedef HentaiDbCard = ({
  String path,
  String title,
  String? cover,
  HentaiDbFace face,
});

/// Cards from a listing page: anchors carrying a cover
/// image, classified by face. Reserved/account routes
/// and prohibited titles never show.
List<HentaiDbCard> parseHentaiDbCards(String html) {
  final Document doc = parse(html);
  final Map<String, HentaiDbCard> byPath = {};
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final String? href = a.attributes['href'];
    if (href == null) continue;
    final Uri? uri = Uri.tryParse(
      Uri.parse(hentaiDbBaseUrl).resolve(href).toString(),
    );
    if (uri == null || !isHentaiDbHost(uri.host)) continue;
    final String path = uri.path;
    final Element? img = a.querySelector('img');
    final String? cover = img == null ? null : _imgUrl(img);
    if (cover == null || !_isContentImage(cover)) continue;
    String title =
        a.attributes['title']?.trim() ??
        img?.attributes['alt']?.trim() ??
        a.text.trim();
    if (title.isEmpty) {
      title = path
          .split('/')
          .lastWhere((s) => s.isNotEmpty, orElse: () => '')
          .replaceAll('-', ' ');
    }
    final HentaiDbFace? face = hentaiDbFaceFor(path, '${a.text} $title');
    if (face == null) continue;
    if (prohibitedSignals(
      host: hentaiDbBaseUrl,
      tags: [title],
      description: title,
      rating: Rating.e,
    )) {
      continue;
    }
    byPath.putIfAbsent(
      path,
      () => (path: path, title: title, cover: cover, face: face),
    );
  }
  return byPath.values.toList();
}

/// Manga face only: book cards as pool posts.
List<Post> parseHentaiDbMangaList(String html) => [
  for (final HentaiDbCard card in parseHentaiDbCards(html))
    if (card.face == HentaiDbFace.manga)
      _bookPost(path: card.path, title: card.title, cover: card.cover),
].where((Post p) => !_prohibited(p)).toList();

/// Video face only: episode cards for Streaming.
List<HentaiDbCard> parseHentaiDbVideoList(String html) => [
  for (final HentaiDbCard card in parseHentaiDbCards(html))
    if (card.face == HentaiDbFace.video) card,
];

/// Manga detail: title, tags, artist and reader pages.
({Post post, List<Post> pages}) parseHentaiDbDetail(String html, String path) {
  final Document doc = parse(html);
  final String title =
      doc.querySelector('h1')?.text.trim() ??
      doc
          .querySelector('meta[property="og:title"]')
          ?.attributes['content']
          ?.trim() ??
      path.split('/').last.replaceAll('-', ' ');
  final List<String> tags = [];
  String? artist;
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final String href = a.attributes['href'] ?? '';
    final List<String> seg =
        Uri.tryParse(
          Uri.parse(hentaiDbBaseUrl).resolve(href).toString(),
        )?.pathSegments.where((s) => s.isNotEmpty).toList() ??
        const [];
    if (seg.length >= 2 &&
        const {'tag', 'tags', 'genre', 'genres'}.contains(seg.first)) {
      final String label = a.text.trim().isEmpty ? seg[1] : a.text.trim();
      if (!tags.contains(label)) tags.add(label);
    }
    if (seg.length >= 2 && const {'artist', 'artists'}.contains(seg.first)) {
      artist ??= a.text.trim().isEmpty ? seg[1] : a.text.trim();
    }
  }
  final Element scope =
      doc.querySelector('article') ??
      doc.querySelector('main') ??
      doc.body ??
      doc.documentElement!;
  final List<String> images = [];
  for (final Element img in scope.querySelectorAll('img')) {
    final String? url = _imgUrl(img);
    if (url == null || !_isContentImage(url) || images.contains(url)) {
      continue;
    }
    images.add(url);
  }
  final int bookId = hentaiDbId('book:$path');
  final List<Post> pages = [
    for (int i = 0; i < images.length; i++)
      Post(
        id: hentaiDbId('page:$path:${i + 1}'),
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
        rating: Rating.e,
        favCount: 0,
        isFavorited: false,
        commentCount: 0,
        description: '$title — página ${i + 1}',
        sources: ['$hentaiDbBaseUrl$path'],
        pools: [bookId],
        relationships: Relationships(
          parentId: bookId,
          hasChildren: false,
          hasActiveChildren: false,
          children: const [],
        ),
      ),
  ];
  for (final Post page in pages) {
    registerHentaiDbPost(page, path);
  }
  final Post post = _bookPost(
    path: path,
    title: title,
    cover: images.firstOrNull,
    tags: tags,
    artist: artist,
    children: [for (final Post p in pages) p.id],
  );
  return (post: post, pages: pages);
}

/// Video detail: the direct mp4 the page itself offers
/// (download anchor / video source), or null. Never a
/// guessed stream and never a download of anything else.
String? parseHentaiDbVideoStream(String html) {
  final Document doc = parse(html);
  for (final Element el in doc.querySelectorAll('video[src], source[src]')) {
    final String? src = el.attributes['src']?.trim();
    if (src != null && src.isNotEmpty) {
      return Uri.parse(hentaiDbBaseUrl).resolve(src).toString();
    }
  }
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final String href = a.attributes['href'] ?? '';
    if (href.toLowerCase().contains('.mp4')) {
      return Uri.parse(hentaiDbBaseUrl).resolve(href).toString();
    }
  }
  return null;
}

bool _looksLikeWall(String html) {
  final String lower = html.toLowerCase();
  return lower.contains('just a moment') ||
      lower.contains('cf-challenge') ||
      lower.contains('checking your browser') ||
      lower.contains('attention required');
}

const String _wallMessage =
    'HentaiDB respondió con comprobación de Cloudflare '
    'o sin tarjetas guest. No crees cuenta ni des tu '
    'contraseña en ese dominio nuevo; reintenta en un '
    'momento y, si sigue, hace falta un HAR sanitizado '
    'de Home (guest, sin sesión).';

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
      _logger.info('HentaiDb leg outcome=wall');
      throw const HentaiDbException(_wallMessage);
    }
    return html;
  } on DioException catch (e) {
    _logger.info('HentaiDb leg outcome=error status=${e.response?.statusCode}');
    if (e.response?.statusCode == 403 || e.response?.statusCode == 503) {
      throw const HentaiDbException(_wallMessage);
    }
    rethrow;
  }
}

/// Guest home listing, split by face by the parsers.
/// Search terms filter the guest listing locally (no
/// verified search route; never invented), and page 2+
/// answers empty instead of repeating page 1.
Future<List<Post>> hentaiDbMangaSearch(
  Dio dio, {
  String tags = '',
  int page = 1,
  CancelToken? cancelToken,
}) async {
  if (page > 1) return const [];
  final String html = await _fetchHtml(
    dio,
    '$hentaiDbBaseUrl/',
    cancelToken: cancelToken,
  );
  List<Post> posts = parseHentaiDbMangaList(html);
  final List<String> words = tags
      .trim()
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty && !w.contains(':') && !w.startsWith('-'))
      .map((w) => w.replaceAll('_', ' '))
      .toList();
  if (words.isNotEmpty) {
    posts = posts
        .where(
          (Post p) => words.every(
            (String w) =>
                p.description.toLowerCase().contains(w) ||
                p.allTags.any((String t) => t.replaceAll('_', ' ') == w),
          ),
        )
        .toList();
  }
  _logger.info(
    'HentaiDb leg face=manga outcome=${posts.isEmpty ? 'empty' : 'ok'} '
    'page=$page posts=${posts.length}',
  );
  if (posts.isEmpty && words.isEmpty) {
    throw const HentaiDbException(_wallMessage);
  }
  return posts;
}

/// Guest video listing for Streaming, video face only.
Future<List<HentaiDbCard>> hentaiDbVideoSearch(
  Dio dio, {
  CancelToken? cancelToken,
}) async {
  final String html = await _fetchHtml(
    dio,
    '$hentaiDbBaseUrl/',
    cancelToken: cancelToken,
  );
  final List<HentaiDbCard> cards = parseHentaiDbVideoList(html);
  _logger.info(
    'HentaiDb leg face=video outcome=${cards.isEmpty ? 'empty' : 'ok'} '
    'cards=${cards.length}',
  );
  if (cards.isEmpty) {
    throw const HentaiDbException(_wallMessage);
  }
  return cards;
}

Future<({Post post, List<Post> pages})> hentaiDbDetail(
  Dio dio,
  String path, {
  CancelToken? cancelToken,
}) async {
  final String html = await _fetchHtml(
    dio,
    '$hentaiDbBaseUrl$path',
    cancelToken: cancelToken,
  );
  final ({Post post, List<Post> pages}) detail = parseHentaiDbDetail(
    html,
    path,
  );
  if (_prohibited(detail.post)) {
    throw UnsupportedError(prohibitedContentMessage);
  }
  _logger.info('HentaiDb leg outcome=detail pages=${detail.pages.length}');
  return detail;
}
