/// VerComicsPorno (§993) and VerMangaPorno (§1007,
/// Okami HAR 2026-12-25): adult comics/manga in
/// Spanish, same PanelPress WordPress family, Manga/
/// Series only. HAR-proven guest routes, no cookies:
/// VerComicsPorno Home `/sex-comixxx[/page/N]`, tag
/// `/tags/<tag>`, artist `/artistas/<x>`, search form
/// `/sex-comixxx?s=`, comic at root slug; VerMangaPorno
/// Home `/manga-hentai-xxx[/page/N/]`, tag
/// `/tags/<tag>/page/N/`, search `/manga-hentai-xxx/?s=`,
/// manga at `/doujins/<slug>/`. Cards are `pp-card`
/// articles, reader pages live in `.pp-comic-content`,
/// tags are `pp-tag` chips (`#Artist: X` = artist).
/// Optional website session for the Cloudflare wall,
/// no API key invented, no local like (Bookmarks).
/// NSFW always, hard prohibited block every surface.
library;

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

const String verComicsPornoBaseUrl = 'https://vercomicsporno.com';
const String verMangaPornoBaseUrl = 'https://vermangasporno.com';

class _Site {
  const _Site({
    required this.name,
    required this.base,
    required this.homePath,
    required this.detailPrefix,
  });
  final String name;
  final String base;
  final String homePath;

  /// '' for VerComicsPorno root slugs, 'doujins' for
  /// VerMangaPorno.
  final String detailPrefix;
  Logger get logger => Logger(name);
  bool isHost(String host) => detailPrefix.isEmpty
      ? isVerComicsPornoHost(host)
      : isVerMangaPornoHost(host);
  String detailUrl(String slug) =>
      detailPrefix.isEmpty ? '$base/$slug' : '$base/$detailPrefix/$slug/';
}

const _Site _comics = _Site(
  name: 'VerComicsPorno',
  base: verComicsPornoBaseUrl,
  homePath: '/sex-comixxx',
  detailPrefix: '',
);
const _Site _manga = _Site(
  name: 'VerMangaPorno',
  base: verMangaPornoBaseUrl,
  homePath: '/manga-hentai-xxx',
  detailPrefix: 'doujins',
);

class VerComicsPornoException implements Exception {
  const VerComicsPornoException(this.message);
  final String message;
  @override
  String toString() => message;
}

typedef VerMangaPornoException = VerComicsPornoException;

/// Stable positive id from a slug (FNV-1a), registry
/// resolves it back within the run.
int verComicsPornoId(String key) {
  int hash = 0x811c9dc5;
  for (final int unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash == 0 ? 1 : hash;
}

final Map<int, String> _slugById = {};
final Map<int, _Site> _siteById = {};
final Map<int, Post> _knownPosts = {};

void _register(_Site site, Post post, String slug) {
  _slugById[post.id] = slug;
  _siteById[post.id] = site;
  _knownPosts[post.id] = post;
}

void registerVerComicsPornoPost(Post post, String slug) =>
    _register(_comics, post, slug);

String? verComicsPornoSlugForId(int id) =>
    _siteById[id] == _comics ? _slugById[id] : null;
String? verMangaPornoSlugForId(int id) =>
    _siteById[id] == _manga ? _slugById[id] : null;
Post? verComicsPornoKnownPost(int id) =>
    _siteById[id] == _comics ? _knownPosts[id] : null;
Post? verMangaPornoKnownPost(int id) =>
    _siteById[id] == _manga ? _knownPosts[id] : null;

const Set<String> _reservedSlugs = {
  'etiquetas',
  'tags',
  'artistas',
  'artista',
  'exclusivos',
  'comics-random',
  'comics-fanbox',
  'concurso-web',
  'listado-de-artistas',
  'lista-de-artistas',
  'sex-comixxx',
  'manga-hentai-xxx',
  'manga-hentaii',
  'doujins',
  'favoritos',
  'page',
  'category',
  'tag',
  'author',
  'search',
  'wp-admin',
  'wp-login.php',
  'feed',
  'inicio',
  'home',
  'contacto',
  'dmca',
  'privacidad',
  'terminos',
  'aportes',
  'vcpvip',
  'vip',
};

bool _isComicSlug(String slug) =>
    slug.isNotEmpty &&
    !_reservedSlugs.contains(slug.toLowerCase()) &&
    !slug.toLowerCase().startsWith('wp-') &&
    RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]*$').hasMatch(slug);

String _tag(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

String? _imgUrl(_Site site, Element img) {
  for (final String attr in ['data-src', 'data-lazy-src', 'src']) {
    final String? value = img.attributes[attr]?.trim();
    if (value != null && value.isNotEmpty && !value.startsWith('data:')) {
      return Uri.parse(site.base).resolve(value).toString();
    }
  }
  final String? srcset = img.attributes['srcset'];
  if (srcset != null && srcset.trim().isNotEmpty) {
    final String first = srcset.split(',').first.trim().split(' ').first;
    if (first.isNotEmpty) {
      return Uri.parse(site.base).resolve(first).toString();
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
      lower.contains('gravatar') ||
      lower.contains('vip-') ||
      lower.contains('vcpvip')) {
    return false;
  }
  return RegExp(r'\.(jpe?g|png|webp|gif|avif)(\?|$)').hasMatch(lower);
}

Post _comicPost(
  _Site site, {
  required String slug,
  required String title,
  String? cover,
  List<String> tags = const [],
  String? artist,
  String description = '',
  List<int> children = const [],
}) {
  final int id = verComicsPornoId('${site.base}:comic:$slug');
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
    description: description.isEmpty ? title : '$title\n$description',
    sources: [site.detailUrl(slug)],
    pools: [id],
    relationships: Relationships(
      parentId: null,
      hasChildren: children.isNotEmpty,
      hasActiveChildren: children.isNotEmpty,
      children: children,
    ),
  );
  _register(site, post, slug);
  return post;
}

bool _prohibited(_Site site, Post post) =>
    postIsProhibited(host: site.base, post: post);

String? _slugFromHref(_Site site, String href) {
  final Uri? uri = Uri.tryParse(Uri.parse(site.base).resolve(href).toString());
  if (uri == null || !site.isHost(uri.host)) return null;
  final List<String> seg = uri.pathSegments
      .map(Uri.decodeComponent)
      .where((s) => s.isNotEmpty)
      .toList();
  if (site.detailPrefix.isEmpty) {
    return seg.length == 1 && _isComicSlug(seg.first) ? seg.first : null;
  }
  return seg.length == 2 &&
          seg.first == site.detailPrefix &&
          _isComicSlug(seg[1])
      ? seg[1]
      : null;
}

/// Comic cards from a listing page: `pp-card` articles
/// (HAR §1007), anchor scan as fallback.
List<Post> _parseList(_Site site, String html) {
  final Document doc = parse(html);
  final Map<String, Post> bySlug = {};
  void add(String slug, String title, String? cover) {
    if (cover == null || !_isContentImage(cover)) return;
    final Post post = _comicPost(
      site,
      slug: slug,
      title: title.isEmpty ? slug.replaceAll('-', ' ') : title,
      cover: cover,
    );
    if (_prohibited(site, post)) return;
    bySlug.putIfAbsent(slug, () => post);
  }

  for (final Element card in doc.querySelectorAll('.pp-card')) {
    final Element? a = card.querySelector('a[href]');
    final String? slug = a == null
        ? null
        : _slugFromHref(site, a.attributes['href'] ?? '');
    if (slug == null) continue;
    final Element? img = card.querySelector('img');
    final String title =
        card.querySelector('.pp-card-title')?.text.trim() ??
        img?.attributes['alt']
            ?.replaceFirst(RegExp(r'^Portada de\s+'), '')
            .trim() ??
        '';
    add(slug, title, img == null ? null : _imgUrl(site, img));
  }
  if (bySlug.isNotEmpty) return bySlug.values.toList();
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final String? slug = _slugFromHref(site, a.attributes['href'] ?? '');
    if (slug == null) continue;
    final Element? img = a.querySelector('img');
    final String title =
        a.attributes['title']?.trim() ??
        img?.attributes['alt']?.trim() ??
        a.text.trim();
    add(slug, title, img == null ? null : _imgUrl(site, img));
  }
  return bySlug.values.toList();
}

List<Post> parseVerComicsPornoList(String html) => _parseList(_comics, html);
List<Post> parseVerMangaPornoList(String html) => _parseList(_manga, html);

/// Detail: title, `pp-tag` tags (`#Artist: X` is the
/// artist), reader pages from `.pp-comic-content`
/// only — related `pp-card` covers never become pages.
({Post post, List<Post> pages}) _parseDetail(
  _Site site,
  String html,
  String slug,
) {
  final Document doc = parse(html);
  final String title =
      doc.querySelector('h1')?.text.trim() ??
      doc
          .querySelector('meta[property="og:title"]')
          ?.attributes['content']
          ?.trim() ??
      slug.replaceAll('-', ' ');
  final List<String> tags = [];
  String? artist;
  for (final Element a in doc.querySelectorAll('a.pp-tag[href]')) {
    String label = a.text.trim().replaceFirst(RegExp(r'^#'), '').trim();
    if (label.isEmpty) continue;
    if (label.toLowerCase().startsWith('artist:')) {
      artist ??= label.substring(7).trim();
      continue;
    }
    if (!tags.contains(label)) tags.add(label);
  }
  if (tags.isEmpty && artist == null) {
    for (final Element a in doc.querySelectorAll('a[href]')) {
      final List<String> seg =
          Uri.tryParse(
            Uri.parse(site.base).resolve(a.attributes['href'] ?? '').toString(),
          )?.pathSegments.where((s) => s.isNotEmpty).toList() ??
          const [];
      if (seg.length >= 2 &&
          (seg.first == 'tags' || seg.first == 'etiquetas')) {
        final String label = a.text.trim().isEmpty ? seg[1] : a.text.trim();
        if (!tags.contains(label)) tags.add(label);
      }
      if (seg.length >= 2 &&
          (seg.first == 'artistas' || seg.first == 'artista')) {
        artist ??= a.text.trim().isEmpty ? seg[1] : a.text.trim();
      }
    }
  }
  final Element scope =
      doc.querySelector('.pp-comic-content') ??
      doc.querySelector('article') ??
      doc.querySelector('.entry-content') ??
      doc.querySelector('main') ??
      doc.body ??
      doc.documentElement!;
  final List<String> images = [];
  for (final Element img in scope.querySelectorAll('img')) {
    Element? node = img.parent;
    bool inCard = false;
    while (node != null && node != scope) {
      if (node.classes.contains('pp-card')) inCard = true;
      node = node.parent;
    }
    if (inCard) continue;
    final String? url = _imgUrl(site, img);
    if (url == null || !_isContentImage(url) || images.contains(url)) {
      continue;
    }
    images.add(url);
  }
  final int comicId = verComicsPornoId('${site.base}:comic:$slug');
  final List<Post> pages = [
    for (int i = 0; i < images.length; i++)
      Post(
        id: verComicsPornoId('${site.base}:page:$slug:${i + 1}'),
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
        sources: [site.detailUrl(slug)],
        pools: [comicId],
        relationships: Relationships(
          parentId: comicId,
          hasChildren: false,
          hasActiveChildren: false,
          children: const [],
        ),
      ),
  ];
  for (final Post page in pages) {
    _register(site, page, slug);
  }
  final Post post = _comicPost(
    site,
    slug: slug,
    title: title,
    cover: images.firstOrNull,
    tags: tags,
    artist: artist,
    children: [for (final Post p in pages) p.id],
  );
  return (post: post, pages: pages);
}

({Post post, List<Post> pages}) parseVerComicsPornoDetail(
  String html,
  String slug,
) => _parseDetail(_comics, html, slug);
({Post post, List<Post> pages}) parseVerMangaPornoDetail(
  String html,
  String slug,
) => _parseDetail(_manga, html, slug);

bool _looksLikeWall(String html) {
  final String lower = html.toLowerCase();
  return lower.contains('just a moment') ||
      lower.contains('cf-challenge') ||
      lower.contains('checking your browser') ||
      lower.contains('attention required');
}

Future<String> _fetchHtml(
  _Site site,
  Dio dio,
  String url, {
  CancelToken? cancelToken,
}) async {
  String wall() =>
      '${site.name} respondió con comprobación de '
      'Cloudflare. Reconecta la sesión web en Editar '
      'cuenta y confirma con la palomita, luego reintenta.';
  try {
    final Response<dynamic> response = await dio.get<dynamic>(
      url,
      options: Options(
        responseType: ResponseType.plain,
        headers: {'Referer': '${site.base}${site.homePath}'},
      ),
      cancelToken: cancelToken,
    );
    final String html = response.data?.toString() ?? '';
    if (_looksLikeWall(html)) {
      site.logger.info('${site.name} leg outcome=wall');
      throw VerComicsPornoException(wall());
    }
    return html;
  } on DioException catch (e) {
    site.logger.info(
      '${site.name} leg outcome=error status=${e.response?.statusCode}',
    );
    if (e.response?.statusCode == 403 || e.response?.statusCode == 503) {
      throw VerComicsPornoException(wall());
    }
    rethrow;
  }
}

/// Listing route for a query (HAR §1007): empty = Home,
/// `tag:<x>` = `/tags/<x>`, `artist:<x>` =
/// `/artistas/<x>` (VerComicsPorno), plain words =
/// WordPress search on the Home path. `order:score`
/// has no verified Hot route, never faked.
String _listUrl(_Site site, String tags, int page) {
  final List<String> words = tags
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty && !w.toLowerCase().startsWith('order:'))
      .toList();
  String? tag;
  String? artist;
  final List<String> text = [];
  for (final String word in words) {
    final String lower = word.toLowerCase();
    if (lower.startsWith('tag:') || lower.startsWith('etiqueta:')) {
      tag = word.substring(word.indexOf(':') + 1).replaceAll('_', '-');
    } else if (lower.startsWith('artist:') || lower.startsWith('artista:')) {
      artist = word.substring(word.indexOf(':') + 1).replaceAll('_', '-');
    } else if (lower.contains(':') || word.startsWith('-')) {
      continue;
    } else {
      text.add(word.replaceAll('_', ' '));
    }
  }
  final String suffix = page > 1 ? 'page/$page/' : '';
  if (artist != null && text.isEmpty && site.detailPrefix.isEmpty) {
    return '${site.base}/artistas/$artist/$suffix';
  }
  if (tag != null && text.isEmpty) {
    return '${site.base}/tags/$tag/$suffix';
  }
  if (text.isEmpty && tag == null && artist == null) {
    return page > 1
        ? '${site.base}${site.homePath}/page/$page/'
        : '${site.base}${site.homePath}';
  }
  final String query = Uri.encodeQueryComponent(
    [...text, ?tag, ?artist].join(' '),
  );
  return page > 1
      ? '${site.base}${site.homePath}/page/$page/?s=$query'
      : '${site.base}${site.homePath}/?s=$query';
}

String verComicsPornoListUrl(String tags, int page) =>
    _listUrl(_comics, tags, page);
String verMangaPornoListUrl(String tags, int page) =>
    _listUrl(_manga, tags, page);

Future<List<Post>> _search(
  _Site site,
  Dio dio, {
  String tags = '',
  int page = 1,
  CancelToken? cancelToken,
}) async {
  final String html = await _fetchHtml(
    site,
    dio,
    _listUrl(site, tags, page),
    cancelToken: cancelToken,
  );
  final List<Post> posts = _parseList(site, html);
  site.logger.info(
    '${site.name} leg outcome=${posts.isEmpty ? 'empty' : 'ok'} '
    'page=$page posts=${posts.length}',
  );
  return posts;
}

Future<List<Post>> verComicsPornoSearch(
  Dio dio, {
  String tags = '',
  int page = 1,
  CancelToken? cancelToken,
}) => _search(_comics, dio, tags: tags, page: page, cancelToken: cancelToken);

Future<List<Post>> verMangaPornoSearch(
  Dio dio, {
  String tags = '',
  int page = 1,
  CancelToken? cancelToken,
}) => _search(_manga, dio, tags: tags, page: page, cancelToken: cancelToken);

Future<({Post post, List<Post> pages})> _detail(
  _Site site,
  Dio dio,
  String slug, {
  CancelToken? cancelToken,
}) async {
  final String html = await _fetchHtml(
    site,
    dio,
    site.detailUrl(slug),
    cancelToken: cancelToken,
  );
  final ({Post post, List<Post> pages}) detail = _parseDetail(site, html, slug);
  if (_prohibited(site, detail.post)) {
    throw UnsupportedError(prohibitedContentMessage);
  }
  site.logger.info(
    '${site.name} leg outcome=detail pages=${detail.pages.length}',
  );
  return detail;
}

Future<({Post post, List<Post> pages})> verComicsPornoDetail(
  Dio dio,
  String slug, {
  CancelToken? cancelToken,
}) => _detail(_comics, dio, slug, cancelToken: cancelToken);

Future<({Post post, List<Post> pages})> verMangaPornoDetail(
  Dio dio,
  String slug, {
  CancelToken? cancelToken,
}) => _detail(_manga, dio, slug, cancelToken: cancelToken);
