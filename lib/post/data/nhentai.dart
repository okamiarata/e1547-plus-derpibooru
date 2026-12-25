/// nhentai (§994, Okami 2026-12-24 19:28 CST: «Y
/// tambien hay que meter nhentai y comix»). Adult
/// doujinshi/manga archive, Manga/Series only. Guest
/// reads over the site's own API v2 (verified live
/// 2026-12-24: `/api/v2/galleries` recent,
/// `/api/v2/search` with booru-like query and sort,
/// `/api/v2/galleries/<id>` detail with pages,
/// `/api/v2/galleries/random`), optional website
/// session for the account, no API key offered (the
/// optional key third parties use for favourites is
/// not verified here), no local like (Bookmarks).
/// NSFW always. Hard prohibited block in every
/// surface: search always excludes the minor tags
/// server-side and list/detail filter them again by
/// tag id/name, never a navigable category.
library;

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';

final _logger = Logger('Nhentai');

const String nhentaiBaseUrl = 'https://nhentai.net';
const String _thumbBase = 'https://t.nhentai.net';
const String _pageBase = 'https://i.nhentai.net';

/// Tag ids verified live 2026-12-24 via
/// `/api/v2/tags/tag/<slug>`: lolicon, shotacon,
/// toddlercon. List rows carry only tag ids, so the
/// hard block filters on these before any card paints.
const Set<int> nhentaiProhibitedTagIds = {19440, 32341, 159421};

const List<String> _exclusions = ['-lolicon', '-shotacon', '-toddlercon'];

class NhentaiException implements Exception {
  const NhentaiException(this.message);
  final String message;
  @override
  String toString() => message;
}

final Map<int, Post> _knownPosts = {};

void registerNhentaiPost(Post post) => _knownPosts[post.id] = post;
Post? nhentaiKnownPost(int id) => _knownPosts[id];

/// Page child id: gallery id scaled past any page
/// count, so detail/pool resolution stays exact.
int nhentaiPageId(int galleryId, int page) => galleryId * 10000 + page;
int? nhentaiGalleryIdForPage(int id) =>
    id > 10000 && id % 10000 != 0 ? id ~/ 10000 : null;

String _tag(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

String? _mediaUrl(String base, Object? path) {
  final String value = path?.toString().trim() ?? '';
  if (value.isEmpty) return null;
  if (value.startsWith('http')) return value;
  return '$base/${value.replaceFirst(RegExp(r'^/+'), '')}';
}

bool _prohibited(Post post) =>
    postIsProhibited(host: nhentaiBaseUrl, post: post);

Post _galleryPost(Map<String, dynamic> row) {
  final int id = (row['id'] as num).toInt();
  final String title =
      (row['english_title'] ?? row['japanese_title'] ?? 'nhentai #$id')
          .toString();
  final String? thumb = _mediaUrl(_thumbBase, row['thumbnail']);
  final Post post = Post(
    id: id,
    file: thumb,
    sample: thumb,
    preview: thumb,
    width: (row['thumbnail_width'] as num?)?.toInt() ?? 0,
    height: (row['thumbnail_height'] as num?)?.toInt() ?? 0,
    ext: 'webp',
    size: 0,
    variants: null,
    tags: const {},
    uploaderId: 0,
    uploaderName: null,
    createdAt: DateTime.fromMillisecondsSinceEpoch(0),
    updatedAt: null,
    score: 0,
    vote: null,
    isDeleted: false,
    rating: Rating.e,
    favCount: (row['num_favorites'] as num?)?.toInt() ?? 0,
    isFavorited: false,
    commentCount: 0,
    description: title,
    sources: ['$nhentaiBaseUrl/g/$id/'],
    pools: [id],
    relationships: const Relationships(
      parentId: null,
      hasChildren: true,
      hasActiveChildren: true,
      children: [],
    ),
  );
  registerNhentaiPost(post);
  return post;
}

/// List rows (recent/search/popular): prohibited tag
/// ids and prohibited titles never paint a card.
List<Post> parseNhentaiList(Object? data) {
  final List<dynamic> rows = switch (data) {
    final Map<String, dynamic> map => (map['result'] as List?) ?? const [],
    final List<dynamic> list => list,
    _ => const [],
  };
  final List<Post> posts = [];
  for (final dynamic row in rows) {
    if (row is! Map) continue;
    final Map<String, dynamic> map = Map<String, dynamic>.from(row);
    final List<dynamic> tagIds = (map['tag_ids'] as List?) ?? const [];
    if (tagIds.any(
      (id) => id is num && nhentaiProhibitedTagIds.contains(id.toInt()),
    )) {
      continue;
    }
    if (map['id'] is! num) continue;
    final Post post = _galleryPost(map);
    if (_prohibited(post)) continue;
    posts.add(post);
  }
  return posts;
}

/// Detail: tags by type, artist/group/parody, cover
/// and reader pages in order.
({Post post, List<Post> pages}) parseNhentaiDetail(Map<String, dynamic> data) {
  final int id = (data['id'] as num).toInt();
  final Map<String, dynamic> titleMap = data['title'] is Map
      ? Map<String, dynamic>.from(data['title'] as Map)
      : const {};
  final String title =
      (titleMap['english'] ?? titleMap['japanese'] ?? 'nhentai #$id')
          .toString();
  final Map<String, List<String>> tags = {};
  String? artist;
  for (final dynamic raw in (data['tags'] as List?) ?? const []) {
    if (raw is! Map) continue;
    final String type = (raw['type'] ?? 'tag').toString();
    final String name = (raw['name'] ?? '').toString();
    if (name.isEmpty) continue;
    final String bucket = switch (type) {
      'artist' => 'artist',
      'group' => 'artist',
      'parody' => 'copyright',
      'character' => 'character',
      'language' => 'general',
      'category' => 'general',
      _ => 'general',
    };
    tags.putIfAbsent(bucket, () => []).add(_tag(name));
    if (type == 'artist') artist ??= name;
  }
  final Map<String, dynamic> coverMap = data['cover'] is Map
      ? Map<String, dynamic>.from(data['cover'] as Map)
      : const {};
  final Map<String, dynamic> thumbMap = data['thumbnail'] is Map
      ? Map<String, dynamic>.from(data['thumbnail'] as Map)
      : const {};
  final String? cover = _mediaUrl(_thumbBase, coverMap['path']);
  final String? thumb = _mediaUrl(_thumbBase, thumbMap['path']) ?? cover;
  final List<dynamic> pageRows = (data['pages'] as List?) ?? const [];
  final List<Post> pages = [];
  for (int i = 0; i < pageRows.length; i++) {
    final dynamic raw = pageRows[i];
    if (raw is! Map) continue;
    final int number = (raw['number'] as num?)?.toInt() ?? i + 1;
    final String? file = _mediaUrl(_pageBase, raw['path']);
    final String? pageThumb = _mediaUrl(_thumbBase, raw['thumbnail']);
    final Post page = Post(
      id: nhentaiPageId(id, number),
      file: file,
      sample: file,
      preview: pageThumb ?? file,
      width: (raw['width'] as num?)?.toInt() ?? 0,
      height: (raw['height'] as num?)?.toInt() ?? 0,
      ext: 'webp',
      size: 0,
      variants: null,
      tags: tags,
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
      description: '$title — página $number',
      sources: ['$nhentaiBaseUrl/g/$id/$number/'],
      pools: [id],
      relationships: Relationships(
        parentId: id,
        hasChildren: false,
        hasActiveChildren: false,
        children: const [],
      ),
    );
    registerNhentaiPost(page);
    pages.add(page);
  }
  final int upload = (data['upload_date'] as num?)?.toInt() ?? 0;
  final Post post = Post(
    id: id,
    file: cover ?? thumb,
    sample: cover ?? thumb,
    preview: thumb,
    width: (coverMap['width'] as num?)?.toInt() ?? 0,
    height: (coverMap['height'] as num?)?.toInt() ?? 0,
    ext: 'webp',
    size: 0,
    variants: null,
    tags: tags,
    uploaderId: 0,
    uploaderName: artist,
    createdAt: upload > 0
        ? DateTime.fromMillisecondsSinceEpoch(upload * 1000)
        : DateTime.fromMillisecondsSinceEpoch(0),
    updatedAt: null,
    score: 0,
    vote: null,
    isDeleted: false,
    rating: Rating.e,
    favCount: (data['num_favorites'] as num?)?.toInt() ?? 0,
    isFavorited: false,
    commentCount: 0,
    description: title,
    sources: ['$nhentaiBaseUrl/g/$id/'],
    pools: [id],
    relationships: Relationships(
      parentId: null,
      hasChildren: pages.isNotEmpty,
      hasActiveChildren: pages.isNotEmpty,
      children: [for (final Post p in pages) p.id],
    ),
  );
  registerNhentaiPost(post);
  return (post: post, pages: pages);
}

/// Query translation: empty = Home recent; `order:score`
/// (Hot) and `order:favcount` = popular search;
/// `order:random` = random draw handled by the caller;
/// plain words and `tag:`/`artist:`/`parody:`/
/// `character:`/`language:`/`category:`/`group:` pass
/// to the site search syntax, exclusions always added.
/// A query naming a prohibited tag answers empty,
/// never the category.
({String path, Map<String, dynamic> query})? nhentaiListRoute(
  String tags,
  int page,
) {
  final List<String> words = tags
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  String? sort;
  final List<String> terms = [];
  for (final String word in words) {
    final String lower = word.toLowerCase();
    if (lower == 'order:score' || lower == 'order:favcount') {
      sort = 'popular';
    } else if (lower == 'order:popular-today') {
      sort = 'popular-today';
    } else if (lower == 'order:popular-week') {
      sort = 'popular-week';
    } else if (lower.startsWith('order:') ||
        lower.startsWith('rating:') ||
        lower.startsWith('pool:')) {
      continue;
    } else {
      terms.add(word.replaceAll('_', ' '));
    }
  }
  final String joined = terms.join(' ').toLowerCase();
  for (final String blocked in ['lolicon', 'shotacon', 'toddlercon']) {
    if (RegExp('(^|\\s|:)-?$blocked(\\s|\$)').hasMatch(joined) &&
        !joined.contains('-$blocked')) {
      return null;
    }
  }
  if (terms.isEmpty && sort == null) {
    return (path: '/api/v2/galleries', query: {'page': page, 'per_page': 25});
  }
  return (
    path: '/api/v2/search',
    query: {
      'query': [...terms, ..._exclusions].join(' '),
      'page': page,
      'per_page': 25,
      'sort': ?sort,
    },
  );
}

Future<Object?> _getJson(
  Dio dio,
  String path, {
  Map<String, dynamic>? query,
  CancelToken? cancelToken,
}) async {
  try {
    final Response<dynamic> response = await dio.get<dynamic>(
      '$nhentaiBaseUrl$path',
      queryParameters: query,
      cancelToken: cancelToken,
    );
    return response.data;
  } on DioException catch (e) {
    _logger.info('Nhentai leg outcome=error status=${e.response?.statusCode}');
    if (e.response?.statusCode == 403 || e.response?.statusCode == 503) {
      throw const NhentaiException(
        'nhentai respondió con comprobación de acceso. '
        'Reconecta la sesión web en Editar cuenta y '
        'confirma con la palomita, luego reintenta.',
      );
    }
    rethrow;
  }
}

Future<List<Post>> nhentaiSearch(
  Dio dio, {
  String tags = '',
  int page = 1,
  CancelToken? cancelToken,
}) async {
  final route = nhentaiListRoute(tags, page);
  if (route == null) {
    _logger.info('Nhentai leg outcome=prohibited-query page=$page');
    return const [];
  }
  final Object? data = await _getJson(
    dio,
    route.path,
    query: route.query,
    cancelToken: cancelToken,
  );
  final List<Post> posts = parseNhentaiList(data);
  _logger.info(
    'Nhentai leg outcome=${posts.isEmpty ? 'empty' : 'ok'} '
    'page=$page posts=${posts.length}',
  );
  return posts;
}

Future<({Post post, List<Post> pages})> nhentaiDetail(
  Dio dio,
  int galleryId, {
  CancelToken? cancelToken,
}) async {
  final Object? data = await _getJson(
    dio,
    '/api/v2/galleries/$galleryId',
    cancelToken: cancelToken,
  );
  if (data is! Map) {
    throw const NhentaiException(
      'nhentai respondió la galería sin datos legibles. '
      'Reintenta en un momento.',
    );
  }
  final detail = parseNhentaiDetail(Map<String, dynamic>.from(data));
  if (_prohibited(detail.post)) {
    throw UnsupportedError(prohibitedContentMessage);
  }
  _logger.info('Nhentai leg outcome=detail pages=${detail.pages.length}');
  return detail;
}

/// Random draw: the site random route answers an id;
/// a prohibited draw is redrawn, bounded.
Future<Post> nhentaiRandom(Dio dio, {CancelToken? cancelToken}) async {
  for (int attempt = 0; attempt < 5; attempt++) {
    final Object? data = await _getJson(
      dio,
      '/api/v2/galleries/random',
      cancelToken: cancelToken,
    );
    final int? id = data is Map && data['id'] is num
        ? (data['id'] as num).toInt()
        : null;
    if (id == null) continue;
    try {
      final detail = await nhentaiDetail(dio, id, cancelToken: cancelToken);
      _logger.info('Nhentai leg outcome=random');
      return detail.post;
    } on Object catch (e) {
      if (e is! UnsupportedError) rethrow;
      continue;
    }
  }
  throw const NhentaiException(
    'nhentai no entregó una galería al azar legible. '
    'Reintenta en un momento.',
  );
}

/// Static Categories taxonomy (site categories,
/// languages and a tag starter set; prohibited tags
/// are never listed). Query opens that search.
const List<({String name, String group, String query})> nhentaiCategories = [
  (name: 'Doujinshi', group: 'Categories', query: 'category:doujinshi'),
  (name: 'Manga', group: 'Categories', query: 'category:manga'),
  (name: 'Artist CG', group: 'Categories', query: 'category:"artist cg"'),
  (name: 'Game CG', group: 'Categories', query: 'category:"game cg"'),
  (name: 'English', group: 'Languages', query: 'language:english'),
  (name: 'Japanese', group: 'Languages', query: 'language:japanese'),
  (name: 'Chinese', group: 'Languages', query: 'language:chinese'),
  (name: 'Furry', group: 'Tags', query: 'tag:furry'),
  (name: 'Full Color', group: 'Tags', query: 'tag:"full color"'),
  (name: 'Vanilla', group: 'Tags', query: 'tag:vanilla'),
  (name: 'Yuri', group: 'Tags', query: 'tag:yuri'),
  (name: 'Yaoi', group: 'Tags', query: 'tag:yaoi'),
];
