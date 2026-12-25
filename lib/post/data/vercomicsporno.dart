/// VerComicsPorno (§993, Okami 2026-12-24 19:27 CST:
/// «VerComicsPorno, por que es muy similar a
/// myhentaigallery pero estan traducidos, y muchos de
/// los que estan en myhentaigallery tambien estan en
/// exhentai o e621»). Adult comics in Spanish, Manga/
/// Series only. Guest HTML reads (home grid, tag pages
/// `/etiquetas/<tag>`, WordPress search `?s=`, comic
/// detail at root slug with reader pages), optional
/// website session for the Cloudflare wall, no API key
/// invented, no local like (Bookmarks). NSFW always,
/// hard prohibited block in every surface. The live
/// domain answers Cloudflare from the VM, so routes are
/// the archived/proposal ones and a wall answers
/// honestly asking for the HAR, never fake cards.
library;

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

final _logger = Logger('VerComicsPorno');

const String verComicsPornoBaseUrl = 'https://vercomicsporno.com';

class VerComicsPornoException implements Exception {
  const VerComicsPornoException(this.message);
  final String message;
  @override
  String toString() => message;
}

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
final Map<int, Post> _knownPosts = {};

void registerVerComicsPornoPost(Post post, String slug) {
  _slugById[post.id] = slug;
  _knownPosts[post.id] = post;
}

String? verComicsPornoSlugForId(int id) => _slugById[id];
Post? verComicsPornoKnownPost(int id) => _knownPosts[id];

const Set<String> _reservedSlugs = {
  'etiquetas',
  'artistas',
  'artista',
  'exclusivos',
  'comics-random',
  'comics-fanbox',
  'concurso-web',
  'listado-de-artistas',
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
  'vcpvip',
  'vip',
};

bool _isComicSlug(String slug) =>
    slug.isNotEmpty &&
    !_reservedSlugs.contains(slug) &&
    !slug.startsWith('wp-') &&
    RegExp(r'^[a-z0-9][a-z0-9-]*$').hasMatch(slug);

String _tag(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

String? _imgUrl(Element img) {
  for (final String attr in ['data-src', 'data-lazy-src', 'src']) {
    final String? value = img.attributes[attr]?.trim();
    if (value != null && value.isNotEmpty && !value.startsWith('data:')) {
      return Uri.parse(verComicsPornoBaseUrl).resolve(value).toString();
    }
  }
  final String? srcset = img.attributes['srcset'];
  if (srcset != null && srcset.trim().isNotEmpty) {
    final String first = srcset.split(',').first.trim().split(' ').first;
    if (first.isNotEmpty) {
      return Uri.parse(verComicsPornoBaseUrl).resolve(first).toString();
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

Post _comicPost({
  required String slug,
  required String title,
  String? cover,
  List<String> tags = const [],
  String? artist,
  String description = '',
  List<int> children = const [],
}) {
  final int id = verComicsPornoId('comic:$slug');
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
    sources: ['$verComicsPornoBaseUrl/$slug'],
    pools: [id],
    relationships: Relationships(
      parentId: null,
      hasChildren: children.isNotEmpty,
      hasActiveChildren: children.isNotEmpty,
      children: children,
    ),
  );
  registerVerComicsPornoPost(post, slug);
  return post;
}

bool _prohibited(Post post) =>
    postIsProhibited(host: verComicsPornoBaseUrl, post: post);

/// Comic cards from a listing page (home/tag/search):
/// anchors to a root slug carrying a cover image.
List<Post> parseVerComicsPornoList(String html) {
  final Document doc = parse(html);
  final Map<String, Post> bySlug = {};
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final String? href = a.attributes['href'];
    if (href == null) continue;
    final Uri? uri = Uri.tryParse(
      Uri.parse(verComicsPornoBaseUrl).resolve(href).toString(),
    );
    if (uri == null || !isVerComicsPornoHost(uri.host)) continue;
    final List<String> seg = uri.pathSegments
        .where((s) => s.isNotEmpty)
        .toList();
    if (seg.length != 1 || !_isComicSlug(seg.first)) continue;
    final Element? img = a.querySelector('img');
    final String? cover = img == null ? null : _imgUrl(img);
    if (cover == null || !_isContentImage(cover)) continue;
    String title =
        a.attributes['title']?.trim() ??
        img?.attributes['alt']?.trim() ??
        a.text.trim();
    if (title.isEmpty) title = seg.first.replaceAll('-', ' ');
    final Post post = _comicPost(slug: seg.first, title: title, cover: cover);
    if (_prohibited(post)) continue;
    bySlug.putIfAbsent(seg.first, () => post);
  }
  return bySlug.values.toList();
}

/// Detail: title, tags, artist and reader page images.
({Post post, List<Post> pages}) parseVerComicsPornoDetail(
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
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final String href = a.attributes['href'] ?? '';
    final List<String> seg =
        Uri.tryParse(
          Uri.parse(verComicsPornoBaseUrl).resolve(href).toString(),
        )?.pathSegments.where((s) => s.isNotEmpty).toList() ??
        const [];
    if (seg.length >= 2 && seg.first == 'etiquetas') {
      final String label = a.text.trim().isEmpty ? seg[1] : a.text.trim();
      if (!tags.contains(label)) tags.add(label);
    }
    if (seg.length >= 2 &&
        (seg.first == 'artistas' || seg.first == 'artista')) {
      artist ??= a.text.trim().isEmpty ? seg[1] : a.text.trim();
    }
  }
  final Element scope =
      doc.querySelector('article') ??
      doc.querySelector('.entry-content') ??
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
  final int comicId = verComicsPornoId('comic:$slug');
  final List<Post> pages = [
    for (int i = 0; i < images.length; i++)
      Post(
        id: verComicsPornoId('page:$slug:${i + 1}'),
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
        sources: ['$verComicsPornoBaseUrl/$slug'],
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
    registerVerComicsPornoPost(page, slug);
  }
  final Post post = _comicPost(
    slug: slug,
    title: title,
    cover: images.firstOrNull,
    tags: tags,
    artist: artist,
    children: [for (final Post p in pages) p.id],
  );
  return (post: post, pages: pages);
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
      _logger.info('VerComicsPorno leg outcome=wall');
      throw const VerComicsPornoException(
        'VerComicsPorno respondió con comprobación de '
        'Cloudflare. Reconecta la sesión web en Editar '
        'cuenta y confirma con la palomita, luego '
        'reintenta. Si sigue, hace falta un HAR '
        'sanitizado de Home.',
      );
    }
    return html;
  } on DioException catch (e) {
    _logger.info(
      'VerComicsPorno leg outcome=error status=${e.response?.statusCode}',
    );
    if (e.response?.statusCode == 403 || e.response?.statusCode == 503) {
      throw const VerComicsPornoException(
        'VerComicsPorno respondió con comprobación de '
        'Cloudflare. Reconecta la sesión web en Editar '
        'cuenta y confirma con la palomita, luego '
        'reintenta. Si sigue, hace falta un HAR '
        'sanitizado de Home.',
      );
    }
    rethrow;
  }
}

/// Listing route for a query: empty = Home, `tag:<x>` /
/// single known tag word = `/etiquetas/<x>`, plain words
/// = WordPress search. `order:score` has no verified
/// Hot route, so it stays Home order, never faked.
String verComicsPornoListUrl(String tags, int page) {
  final List<String> words = tags
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty && !w.toLowerCase().startsWith('order:'))
      .toList();
  String? tag;
  final List<String> text = [];
  for (final String word in words) {
    final String lower = word.toLowerCase();
    if (lower.startsWith('tag:') || lower.startsWith('etiqueta:')) {
      tag = word.substring(word.indexOf(':') + 1).replaceAll('_', '-');
    } else if (lower.contains(':') || word.startsWith('-')) {
      continue;
    } else {
      text.add(word.replaceAll('_', ' '));
    }
  }
  final String suffix = page > 1 ? 'page/$page/' : '';
  if (tag != null && text.isEmpty) {
    return '$verComicsPornoBaseUrl/etiquetas/$tag/$suffix';
  }
  if (text.isEmpty && tag == null) {
    return '$verComicsPornoBaseUrl/$suffix';
  }
  final String query = Uri.encodeQueryComponent([...text, ?tag].join(' '));
  return page > 1
      ? '$verComicsPornoBaseUrl/page/$page/?s=$query'
      : '$verComicsPornoBaseUrl/?s=$query';
}

Future<List<Post>> verComicsPornoSearch(
  Dio dio, {
  String tags = '',
  int page = 1,
  CancelToken? cancelToken,
}) async {
  final String html = await _fetchHtml(
    dio,
    verComicsPornoListUrl(tags, page),
    cancelToken: cancelToken,
  );
  final List<Post> posts = parseVerComicsPornoList(html);
  _logger.info(
    'VerComicsPorno leg outcome=${posts.isEmpty ? 'empty' : 'ok'} '
    'page=$page posts=${posts.length}',
  );
  return posts;
}

Future<({Post post, List<Post> pages})> verComicsPornoDetail(
  Dio dio,
  String slug, {
  CancelToken? cancelToken,
}) async {
  final String html = await _fetchHtml(
    dio,
    '$verComicsPornoBaseUrl/$slug',
    cancelToken: cancelToken,
  );
  final ({Post post, List<Post> pages}) detail = parseVerComicsPornoDetail(
    html,
    slug,
  );
  if (_prohibited(detail.post)) {
    throw UnsupportedError(prohibitedContentMessage);
  }
  _logger.info(
    'VerComicsPorno leg outcome=detail pages=${detail.pages.length}',
  );
  return detail;
}
