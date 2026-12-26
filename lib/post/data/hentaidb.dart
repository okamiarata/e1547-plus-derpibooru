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

import 'dart:convert';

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

/// §1032 detail already read in this run (book + pages),
/// keyed by path. Opening the pool from a loaded detail
/// must not refetch: Okami 2026-12-25 20:16 CST detail
/// painted, pool answered Failed on the second read.
final Map<String, ({Post post, List<Post> pages})> _detailByPath = {};

({Post post, List<Post> pages})? hentaiDbCachedDetail(String path) =>
    _detailByPath[path];

/// HAR reader route (§1009): /comics/<id>/read, pages
/// under /cm/<key>/. Only for comic detail paths.
String? hentaiDbReaderRoute(String path) {
  final List<String> seg = path.split('/').where((s) => s.isNotEmpty).toList();
  if (seg.length == 2 && seg.first == 'comics') return '$path/read';
  return null;
}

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
  // §1009 HAR routes: /comics/<id> books, /watch/<id>
  // and /s/<id> anime episodes/series, /3d/<id> clips.
  // /r34/<id> carries both galleries and animations
  // (API row v flag), so text decides there.
  if (seg.first == 'comics') return HentaiDbFace.manga;
  if (const {'watch', 's', '3d'}.contains(seg.first)) {
    return HentaiDbFace.video;
  }
  if (videoText && !mangaText) return HentaiDbFace.video;
  if (mangaText && !videoText) return HentaiDbFace.manga;
  if (seg.first == 'r34') return HentaiDbFace.manga;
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
  for (final String attr in [
    'data-src',
    'data-lazy-src',
    'data-original',
    'data-url',
    'data-image',
    'data-full',
    'src',
  ]) {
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
  if (RegExp(r'\.(jpe?g|png|webp|gif|avif)(\?|$)').hasMatch(lower)) {
    return true;
  }
  // §999 reader pages can be extensionless CDN URLs
  // (cover .jpg loaded, pool pages did not): accept the
  // page/image-shaped paths, never logos/avatars above.
  return RegExp(
    r'/(pages?|images?|img|comics?|galler(y|ies)|uploads?|media|cdn)/',
  ).hasMatch(lower);
}

/// Every reader page image URL a detail/reader document
/// carries (§999): img lazy attrs, picture srcset,
/// image anchors, background-image styles and image URLs
/// embedded in script JSON, in document order, deduped.
List<String> parseHentaiDbPageImages(String html) {
  final Document doc = parse(html);
  final List<String> images = [];
  void add(String? url) {
    if (url == null || !_isContentImage(url) || images.contains(url)) return;
    images.add(url);
  }

  for (final Element img in doc.querySelectorAll('img')) {
    add(_imgUrl(img));
  }
  for (final Element source in doc.querySelectorAll('picture source')) {
    final String? srcset = source.attributes['srcset'];
    if (srcset != null && srcset.trim().isNotEmpty) {
      add(
        Uri.parse(
          hentaiDbBaseUrl,
        ).resolve(srcset.split(',').first.trim().split(' ').first).toString(),
      );
    }
  }
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final String href = a.attributes['href'] ?? '';
    if (RegExp(
      r'\.(jpe?g|png|webp|gif|avif)(\?|$)',
    ).hasMatch(href.toLowerCase())) {
      add(Uri.parse(hentaiDbBaseUrl).resolve(href).toString());
    }
  }
  for (final Element el in doc.querySelectorAll('[style]')) {
    final String style = el.attributes['style'] ?? '';
    for (final RegExpMatch m in RegExp(
      r'url\(["\x27]?([^"\x27)]+)',
    ).allMatches(style)) {
      add(Uri.parse(hentaiDbBaseUrl).resolve(m.group(1)!).toString());
    }
  }
  for (final Element script in doc.querySelectorAll('script')) {
    final String text = script.text.replaceAll(r'\/', '/');
    for (final RegExpMatch m in RegExp(
      r'https?://[^\s"\x27]+\.(?:jpe?g|png|webp|gif|avif)(?:\?[^\s"\x27]*)?',
    ).allMatches(text)) {
      add(m.group(0));
    }
  }
  return images;
}

/// Reader route the detail page itself links to (§999),
/// discovered from its own anchors, never invented:
/// same comic id plus a read/reader/page segment.
String? parseHentaiDbReaderPath(String html, String path) {
  final Document doc = parse(html);
  final String id = path.split('/').lastWhere((s) => s.isNotEmpty);
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final Uri? uri = Uri.tryParse(
      Uri.parse(hentaiDbBaseUrl).resolve(a.attributes['href'] ?? '').toString(),
    );
    if (uri == null || !isHentaiDbHost(uri.host)) continue;
    final String candidate = uri.path;
    if (candidate == path || !candidate.contains(id)) continue;
    final List<String> seg = candidate
        .split('/')
        .where((s) => s.isNotEmpty)
        .map((s) => s.toLowerCase())
        .toList();
    if (seg.any(
          const {'read', 'reader', 'page', 'pages', 'chapter'}.contains,
        ) ||
        uri.queryParameters.containsKey('page')) {
      return uri.hasQuery ? '$candidate?${uri.query}' : candidate;
    }
  }
  return null;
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
  String section,
});

/// §1009 streaming/manga section of a real route:
/// anime episodes, R34 videos, 3D animations, comics.
String hentaiDbSectionForPath(String path) {
  final List<String> seg = path.split('/').where((s) => s.isNotEmpty).toList();
  return switch (seg.firstOrNull) {
    'watch' || 's' => 'Anime H',
    'r34' => 'R34',
    '3d' => '3D',
    _ => 'Comics',
  };
}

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
      () => (
        path: path,
        title: title,
        cover: cover,
        face: face,
        section: hentaiDbSectionForPath(path),
      ),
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
    // §1009 HAR detail tags are ?tag=/?parody= links
    // on the listing route, not /tag/<name> paths.
    final Uri? link = Uri.tryParse(
      Uri.parse(hentaiDbBaseUrl).resolve(href).toString(),
    );
    final String? tagParam =
        link?.queryParameters['tag'] ?? link?.queryParameters['parody'];
    if (tagParam != null && tagParam.isNotEmpty && !tags.contains(tagParam)) {
      tags.add(tagParam);
    }
    if (seg.length >= 2 && const {'artist', 'artists'}.contains(seg.first)) {
      artist ??= a.text.trim().isEmpty ? seg[1] : a.text.trim();
    }
  }
  List<String> images = parseHentaiDbPageImages(html);
  // §1009: reader pages share the cover /cm/<key>/
  // folder; related covers (/i/320/cm/…) are not pages.
  final RegExp cmKey = RegExp(r'/cm/([^/]+)/');
  final String? key = images
      .map((String u) => cmKey.firstMatch(u)?.group(1))
      .whereType<String>()
      .firstOrNull;
  if (key != null) {
    final List<String> own = images
        .where((String u) => u.contains('/cm/$key/') && !u.contains('/i/'))
        .toList();
    if (own.isNotEmpty) images = own;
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
    'momento y, si sigue, exporta el log (línea '
    'HentaiDb leg) sin reenviar HAR ya servidos.';

/// §1044 (Okami 2026-12-25 20:43 CST): Streaming
/// answered Could not browse Cloudflare/sin tarjetas
/// while the HAR §1009 guest pages carry cards. The
/// Streaming face reads through a bare Dio (no app
/// agent, no browser agent) and the identity Dio sent
/// the app agent; Cloudflare walls both shapes on this
/// host, the VerComicsPorno §1007 failure. Every guest
/// read carries the HAR shape: browser agent matching
/// platform + own Referer, never a cookie (guest only,
/// §1038: no account/session/API key exists here).
Map<String, String> hentaiDbGuestHeaders({bool api = false}) => {
  'User-Agent': browserUserAgentForPlatform,
  'Referer': '$hentaiDbBaseUrl/',
  'Accept': api
      ? 'application/json'
      : 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
  'Accept-Language': 'es-MX,es;q=0.9,en;q=0.8',
};

Future<String> _fetchHtml(
  Dio dio,
  String url, {
  CancelToken? cancelToken,
}) async {
  try {
    final Response<dynamic> response = await dio.get<dynamic>(
      url,
      options: Options(
        responseType: ResponseType.plain,
        headers: hentaiDbGuestHeaders(),
      ),
      cancelToken: cancelToken,
    );
    final String html = response.data?.toString() ?? '';
    if (!_looksLikeWall(html)) return html;
    _logger.info('HentaiDb leg outcome=wall');
  } on DioException catch (e) {
    _logger.info('HentaiDb leg outcome=error status=${e.response?.statusCode}');
    if (e.response?.statusCode != 403 && e.response?.statusCode != 503) {
      rethrow;
    }
  }
  // §1045 (Okami 2026-12-25 21:32 CST): Manga also
  // answered Failed Cloudflare on device even with the
  // §1044 HAR shape — plain HTTP is walled on this host
  // from the phone. Second leg: read the same guest
  // page inside the hidden WebView (real browser,
  // pattern Comix §1031/PawPalz §1021). Guest only: no
  // account/session is saved or offered; any clearance
  // stays inside the WebView transport.
  final WebsiteDocumentReader? reader = websiteDocumentReader;
  if (reader != null) {
    try {
      final String html = await reader(
        host: hentaiDbBaseUrl,
        url: url,
      ).timeout(const Duration(seconds: 25));
      if (html.isNotEmpty && !_looksLikeWall(html)) {
        _logger.info('HentaiDb leg leg=hidden outcome=ok');
        return html;
      }
      _logger.info('HentaiDb leg leg=hidden outcome=empty');
    } on Object {
      _logger.info('HentaiDb leg leg=hidden outcome=error');
    }
  }
  throw const HentaiDbException(_wallMessage);
}

/// §1009 HAR API rows: comics/r34 rows carry
/// k/s/t/a/n/c/h (r34 adds v=1 for animations);
/// 3d rows carry id/s/t/p/d/m/v. Prohibited titles
/// never show, in either face.
List<HentaiDbCard> parseHentaiDbApiCards(
  String body, {
  required String section,
}) {
  final Object? decoded = jsonDecode(body);
  // §1069: tolerate the row containers/field spellings
  // the guest API answers with on device (rows list,
  // bare list, data/items/comics/results; t/title/name,
  // h/href/url/path, c/p/cover/image/thumb). A body the
  // hidden leg fetched fine must not parse to zero and
  // fall through to the wall message.
  List<dynamic> rows = const [];
  if (decoded is List) {
    rows = decoded;
  } else if (decoded is Map) {
    for (final String key in ['rows', 'data', 'items', 'comics', 'results']) {
      if (decoded[key] is List) {
        rows = decoded[key] as List<dynamic>;
        break;
      }
    }
  }
  String field(Map<dynamic, dynamic> row, List<String> keys) {
    for (final String key in keys) {
      final String value = '${row[key] ?? ''}'.trim();
      if (value.isNotEmpty && value != 'null') return value;
    }
    return '';
  }

  final List<HentaiDbCard> cards = [];
  for (final dynamic row in rows) {
    if (row is! Map) continue;
    final String title = field(row, ['t', 'title', 'name']);
    if (title.isEmpty) continue;
    final bool isVideoRow = row['v'] == 1 || section == '3D';
    if (section == 'R34' && !isVideoRow) continue;
    String path = field(row, ['h', 'href', 'url', 'path']);
    if (path.startsWith('http')) {
      path = Uri.tryParse(path)?.path ?? path;
    }
    if (path.isEmpty && section == 'Comics') {
      final String id = field(row, ['k', 'id']);
      if (id.isNotEmpty) path = '/comics/$id';
    }
    if (path.isEmpty) continue;
    if (!path.startsWith('/')) path = '/$path';
    // Faces never mix: the manga face keeps only book
    // routes, the video face never takes a book route.
    if (section == 'Comics' && !path.startsWith('/comics/')) continue;
    if (section != 'Comics' && path.startsWith('/comics/')) continue;
    final String coverRaw = field(row, [
      'c',
      'p',
      'cover',
      'image',
      'thumb',
      'thumbnail',
    ]);
    if (prohibitedSignals(
      host: hentaiDbBaseUrl,
      tags: [
        title,
        field(row, ['a', 'artist']),
      ],
      description: title,
      rating: Rating.e,
    )) {
      continue;
    }
    cards.add((
      path: path,
      title: title,
      cover: coverRaw.isEmpty
          ? null
          : Uri.parse(hentaiDbBaseUrl).resolve(coverRaw).toString(),
      face: section == 'Comics' ? HentaiDbFace.manga : HentaiDbFace.video,
      section: section,
    ));
  }
  return cards;
}

Future<String> _fetchApi(
  Dio dio,
  String path,
  Map<String, String> query, {
  CancelToken? cancelToken,
}) async {
  final Uri uri = Uri.parse(
    '$hentaiDbBaseUrl$path',
  ).replace(queryParameters: query);
  try {
    final Response<dynamic> response = await dio.get<dynamic>(
      uri.toString(),
      options: Options(
        responseType: ResponseType.plain,
        headers: hentaiDbGuestHeaders(api: true),
      ),
      cancelToken: cancelToken,
    );
    final String body = response.data?.toString() ?? '';
    if (body.isNotEmpty && !_looksLikeWall(body)) return body;
  } on DioException catch (e) {
    _logger.info(
      'HentaiDb leg leg=api-dio outcome=error '
      'status=${e.response?.statusCode}',
    );
    if (e.response?.statusCode != 403 && e.response?.statusCode != 503) {
      rethrow;
    }
  }
  // §1045: same hidden guest leg for the JSON API,
  // standing on the face page (Comics for manga, home
  // for video) so the XHR carries the site shape.
  final WebsiteJsonFetcher? fetcher = websiteJsonFetcher;
  if (fetcher != null) {
    // §1069 (Okami 2026-12-26 00:49 CST: «Hentaidb no
    // funciona en manga» while Streaming home loaded):
    // standing on /comics can itself be the walled leg,
    // so the comics API retries standing on the guest
    // home that already clears. Guest only either way.
    final List<String> standings = path.contains('comics')
        ? ['$hentaiDbBaseUrl/comics', '$hentaiDbBaseUrl/']
        : ['$hentaiDbBaseUrl/'];
    for (final String standing in standings) {
      try {
        final String body = await fetcher(
          pageUrl: standing,
          url: uri.toString(),
          headers: const {'Accept': 'application/json'},
        ).timeout(const Duration(seconds: 25));
        if (body.isNotEmpty && !_looksLikeWall(body)) {
          _logger.info(
            'HentaiDb leg leg=api-hidden outcome=ok '
            'standing=${standing.endsWith('/comics') ? 'comics' : 'home'}',
          );
          return body;
        }
        _logger.info('HentaiDb leg leg=api-hidden outcome=empty');
      } on Object {
        _logger.info('HentaiDb leg leg=api-hidden outcome=error');
      }
    }
  }
  throw const HentaiDbException(_wallMessage);
}

/// §1009 manga face from the HAR routes: Home is
/// /comics?sort=new, Hot is the default popular
/// /comics, search /comics?q=, tags /comics?tag= and
/// pagination /api/comics?o=&n=60. Guest only.
Future<List<Post>> hentaiDbMangaSearch(
  Dio dio, {
  String tags = '',
  int page = 1,
  CancelToken? cancelToken,
}) async {
  final Map<String, String> query = {'o': '${(page - 1) * 60}', 'n': '60'};
  final List<String> words = [];
  for (final String token in tags.trim().split(RegExp(r'\s+'))) {
    if (token.isEmpty) continue;
    final String lower = token.toLowerCase();
    if (lower.startsWith('tag:')) {
      query['tag'] = token.substring(4).replaceAll('_', ' ');
    } else if (lower.startsWith('parody:')) {
      query['parody'] = token.substring(7).replaceAll('_', ' ');
    } else if (lower.startsWith('order:')) {
      if (!lower.contains('score') && !lower.contains('popular')) {
        query['sort'] = 'new';
      }
    } else if (!token.contains(':') && !token.startsWith('-')) {
      words.add(token.replaceAll('_', ' '));
    }
  }
  if (words.isNotEmpty) query['q'] = words.join(' ');
  if (!query.containsKey('sort') && query.length == 2) {
    query['sort'] = 'new';
  }
  if (prohibitedSignals(
    host: hentaiDbBaseUrl,
    tags: [query['tag'] ?? '', query['q'] ?? ''],
    description: '',
    rating: Rating.e,
  )) {
    _logger.info('HentaiDb leg face=manga outcome=blocked page=$page');
    return const [];
  }
  List<Post> posts = const [];
  try {
    final String body = await _fetchApi(
      dio,
      '/api/comics',
      query,
      cancelToken: cancelToken,
    );
    posts = [
      for (final HentaiDbCard card in parseHentaiDbApiCards(
        body,
        section: 'Comics',
      ))
        _bookPost(path: card.path, title: card.title, cover: card.cover),
    ].where((Post p) => !_prohibited(p)).toList();
  } on Object catch (e) {
    _logger.info(
      'HentaiDb leg face=manga outcome=api-error '
      'status=${e is DioException ? e.response?.statusCode : null} '
      'wall=${e is HentaiDbException}',
    );
  }
  if (posts.isEmpty && page == 1) {
    final Uri uri = Uri.parse('$hentaiDbBaseUrl/comics').replace(
      queryParameters: {
        for (final MapEntry<String, String> e in query.entries)
          if (e.key != 'o' && e.key != 'n') e.key: e.value,
      },
    );
    try {
      final String html = await _fetchHtml(
        dio,
        uri.toString(),
        cancelToken: cancelToken,
      );
      posts = parseHentaiDbMangaList(html);
    } on Object {
      // §1069: the sorted/search listing leg can wall
      // while plain /comics clears; one plain retry
      // before the honest wall message. Search/tag
      // queries keep their own route (no fake results).
      if (words.isNotEmpty || query.containsKey('tag')) rethrow;
      final String html = await _fetchHtml(
        dio,
        '$hentaiDbBaseUrl/comics',
        cancelToken: cancelToken,
      );
      posts = parseHentaiDbMangaList(html);
      _logger.info(
        'HentaiDb leg face=manga outcome=plain-retry '
        'posts=${posts.length}',
      );
    }
  }
  _logger.info(
    'HentaiDb leg face=manga outcome=${posts.isEmpty ? 'empty' : 'ok'} '
    'page=$page posts=${posts.length}',
  );
  if (posts.isEmpty && words.isEmpty && !query.containsKey('tag')) {
    throw const HentaiDbException(_wallMessage);
  }
  return posts;
}

/// §1009 streaming face (Okami 2026-12-25 14:02 CST):
/// anime h episodes (/watch, series /s), R34 videos
/// (/api/r34 rows v=1) and 3D animations (/3d), never
/// mixed with the manga face. Guest only.
Future<List<HentaiDbCard>> hentaiDbVideoSearch(
  Dio dio, {
  String section = 'home',
  String query = '',
  CancelToken? cancelToken,
}) async {
  final bool popular = section == 'popular';
  final String q = query.trim();
  if (q.isNotEmpty &&
      prohibitedSignals(
        host: hentaiDbBaseUrl,
        tags: [q],
        description: '',
        rating: Rating.e,
      )) {
    _logger.info('HentaiDb leg face=video outcome=blocked');
    return const [];
  }
  final List<HentaiDbCard> cards = [];
  // Anime h: home/search HTML cards (/s, /watch).
  try {
    final Uri animeUri = Uri.parse('$hentaiDbBaseUrl/').replace(
      queryParameters: {
        if (q.isNotEmpty) 'q': q,
        if (popular && q.isEmpty) 'sort': 'popular',
      },
    );
    final String html = await _fetchHtml(
      dio,
      animeUri.toString(),
      cancelToken: cancelToken,
    );
    cards.addAll(
      parseHentaiDbVideoList(
        html,
      ).where((HentaiDbCard c) => c.section == 'Anime H'),
    );
  } on Object catch (e) {
    // §1044: name the leg and its status; a bare
    // outcome=error could not tell wall from parser.
    _logger.info(
      'HentaiDb leg face=video section=anime outcome=error '
      'status=${e is DioException ? e.response?.statusCode : null} '
      'wall=${e is HentaiDbException}',
    );
  }
  // R34 videos only (v=1), never galleries.
  try {
    final String body = await _fetchApi(dio, '/api/r34', {
      'o': '0',
      'n': '60',
      if (popular || q.isNotEmpty) 'sort': 'popular',
      if (q.isNotEmpty) 'q': q,
    }, cancelToken: cancelToken);
    cards.addAll(parseHentaiDbApiCards(body, section: 'R34'));
  } on Object catch (e) {
    // §1044: name the leg and its status; a bare
    // outcome=error could not tell wall from parser.
    _logger.info(
      'HentaiDb leg face=video section=r34 outcome=error '
      'status=${e is DioException ? e.response?.statusCode : null} '
      'wall=${e is HentaiDbException}',
    );
  }
  // 3D animations listing HTML (detail short codes
  // live only in its anchors).
  try {
    final Uri uri3d = Uri.parse('$hentaiDbBaseUrl/3d').replace(
      queryParameters: {
        if (q.isNotEmpty) 'q': q,
        if (popular && q.isEmpty) 'sort': 'popular',
      },
    );
    final String html = await _fetchHtml(
      dio,
      uri3d.toString(),
      cancelToken: cancelToken,
    );
    cards.addAll(
      parseHentaiDbVideoList(html).where((HentaiDbCard c) => c.section == '3D'),
    );
  } on Object catch (e) {
    // §1044: name the leg and its status; a bare
    // outcome=error could not tell wall from parser.
    _logger.info(
      'HentaiDb leg face=video section=3d outcome=error '
      'status=${e is DioException ? e.response?.statusCode : null} '
      'wall=${e is HentaiDbException}',
    );
  }
  _logger.info(
    'HentaiDb leg face=video outcome=${cards.isEmpty ? 'empty' : 'ok'} '
    'section=$section cards=${cards.length}',
  );
  if (cards.isEmpty) {
    throw const HentaiDbException(_wallMessage);
  }
  return cards;
}

/// §1009 series page (/s/<id>): its episode cards.
Future<List<HentaiDbCard>> hentaiDbSeriesEpisodes(
  Dio dio,
  String path, {
  CancelToken? cancelToken,
}) async {
  final String html = await _fetchHtml(
    dio,
    '$hentaiDbBaseUrl$path',
    cancelToken: cancelToken,
  );
  final List<HentaiDbCard> episodes = parseHentaiDbVideoList(
    html,
  ).where((HentaiDbCard c) => c.path.startsWith('/watch/')).toList();
  _logger.info(
    'HentaiDb leg face=video outcome=series episodes=${episodes.length}',
  );
  return episodes;
}

Future<({Post post, List<Post> pages})> hentaiDbDetail(
  Dio dio,
  String path, {
  CancelToken? cancelToken,
  bool preferCache = false,
}) async {
  if (preferCache) {
    final cached = _detailByPath[path];
    if (cached != null && cached.pages.isNotEmpty) {
      _logger.info(
        'HentaiDb leg outcome=pool-cache pages=${cached.pages.length}',
      );
      return cached;
    }
  }
  final String html = await _fetchHtml(
    dio,
    '$hentaiDbBaseUrl$path',
    cancelToken: cancelToken,
  );
  ({Post post, List<Post> pages}) detail = parseHentaiDbDetail(html, path);
  String reader = 'none';
  // §1032: detail alone often carries only the cover;
  // the HAR reader route carries every /cm/ page. Try
  // the linked reader first, then the proven route.
  if (detail.pages.length <= 1) {
    final String? readerPath =
        parseHentaiDbReaderPath(html, path) ?? hentaiDbReaderRoute(path);
    if (readerPath != null) {
      reader = 'present';
      try {
        final String readerHtml = await _fetchHtml(
          dio,
          '$hentaiDbBaseUrl$readerPath',
          cancelToken: cancelToken,
        );
        final ({Post post, List<Post> pages}) read = parseHentaiDbDetail(
          readerHtml,
          path,
        );
        if (read.pages.length > detail.pages.length) {
          detail = (
            post: _bookPost(
              path: path,
              title: detail.post.description,
              cover: detail.post.preview ?? read.pages.first.preview,
              tags: detail.post.allTags.toList(),
              artist: detail.post.uploaderName,
              children: [for (final Post p in read.pages) p.id],
            ),
            pages: read.pages,
          );
        }
      } on Object {
        // Reader wall/error: keep whatever detail carried,
        // never lose a loaded book to the second read.
        reader = 'wall';
      }
    }
  }
  if (_prohibited(detail.post)) {
    throw UnsupportedError(prohibitedContentMessage);
  }
  _logger.info(
    'HentaiDb leg outcome=detail pages=${detail.pages.length} '
    'reader=$reader',
  );
  if (detail.pages.isEmpty) {
    throw const HentaiDbException(
      'HentaiDB cargó la portada pero no entregó las '
      'páginas guest del lector. No crees cuenta en ese '
      'dominio nuevo; reintenta en un momento.',
    );
  }
  _detailByPath[path] = detail;
  return detail;
}
