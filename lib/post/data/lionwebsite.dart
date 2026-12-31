/// LionWebsite (§1280, Okami 2026-12-31; HAR servidos
/// 2026-12-30: home/categories/search/ratings/
/// open-comic): «Mysterious Site of Lion & Melody»,
/// cómics furry adultos, Manga/Series solo. Guest
/// probado por HAR: listado/búsqueda Meilisearch
/// `POST /meili/indexes/galleries/search` (sin cookie
/// en la captura; verificado en vivo 2026-12-31:
/// Meili responde 401 sin Bearer y el token guest
/// sale de `GET /api/search_token`, cacheado en
/// memoria y renovado una vez tras un 401),
/// sorts updated/views/reaction, hits con tags
/// namespaced completos (`artist:`/`character:`/
/// `parody:`/`language:`/`male:`…), portada AVIF y
/// lector `GET /api/gallery/<id>` con `images`/
/// `media`, vista `/view?gid=<id>`. Toggles admin
/// 兽/人/BG/R18-G! (`/api/tags`). Sin cuenta ni
/// favorito probados: guest-only, sin Sign in
/// inventado, sin corazón local (Bookmarks). NSFW
/// siempre. Bloqueo duro de menores con el
/// vocabulario del sitio (`male:shotacon` presente
/// en el catálogo; shotacon/lolicon/loli/shota y
/// compuestos) en listado, búsqueda, detalle y
/// lector: obra con `tags: []` no se muestra nunca
/// a ciegas, y el detalle (que no trae tags) arrastra
/// los del listado o los resuelve buscando su título.
library;

import 'dart:math';

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';

const String lionWebsiteBaseUrl = 'https://h.lionwebsite.xyz';

final Logger _logger = Logger('LionWebsite');

class LionWebsiteException implements Exception {
  const LionWebsiteException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

final Map<int, Post> _knownPosts = {};
final Map<int, int> _comicIdByPageId = {};
final Map<int, ({Post post, List<Post> pages})> _detailCache = {};
final Set<int> _blockedIds = {};

/// Normalized tag -> the site's namespaced spelling
/// (`artist:kamyuel`, `male:big_muscles` back to
/// `male:big muscles`), so a tag tap searches the
/// real tag, never a guessed route.
final Map<String, String> _tagOriginalByNormalized = {};

Post? lionWebsiteKnownPost(int id) => _knownPosts[id];

/// A listing card has tags but no page URLs yet; the
/// detail fetches on open, never the seeded card.
bool isLionWebsitePartialPost(Post post) => post.relationships.children.isEmpty;

String _tag(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

/// §1280 hard block, LionWebsite vocabulary: the
/// catalogue carries `male:shotacon`; every minor
/// token blocks outright in this adult archive,
/// whatever rating a parser assigns. Token-exact.
const Set<String> _lionMinorTokens = {
  'child',
  'children',
  'young',
  'cub',
  'cubs',
  'underage',
  'underaged',
  'minor',
  'minors',
  'teen',
  'teens',
  'teenager',
  'teenagers',
  'preteen',
  'toddler',
  'loli',
  'lolicon',
  'shota',
  'shotacon',
  'pedophilia',
};

bool lionWebsiteTagIsProhibited(String tag) => tag
    .toLowerCase()
    .split(RegExp(r'[^a-z0-9]+'))
    .any(_lionMinorTokens.contains);

bool _prohibited(Post post) =>
    post.allTags.any(lionWebsiteTagIsProhibited) ||
    lionWebsiteTagIsProhibited(post.description) ||
    postIsProhibited(host: lionWebsiteBaseUrl, post: post);

String lionWebsiteDetailUrl(int id) => '$lionWebsiteBaseUrl/view?gid=$id';

int lionWebsitePagePostId(int comicId, int page) => comicId * 10000 + page;

int? lionWebsiteComicIdForPage(int postId) => _comicIdByPageId[postId];

const Map<String, String> _categoryByNamespace = {
  'artist': 'artist',
  'character': 'character',
  'parody': 'copyright',
  'species': 'species',
  'group': 'general',
  'language': 'general',
  'male': 'general',
  'female': 'general',
  'mixed': 'general',
  'other': 'general',
};

/// Namespaced site tags -> app categories. The
/// namespace stays in the original map for search;
/// `language:chinese` paints as `language_chinese`.
({Map<String, List<String>> tags, String? artist}) _mapTags(
  Iterable<dynamic> raw,
) {
  final Map<String, List<String>> tags = {};
  String? artist;
  for (final dynamic entry in raw) {
    final String original = '$entry'.trim();
    if (original.isEmpty) continue;
    final int colon = original.indexOf(':');
    final String namespace = colon > 0
        ? original.substring(0, colon).toLowerCase()
        : 'general';
    final String value = colon > 0 ? original.substring(colon + 1) : original;
    final String category = _categoryByNamespace[namespace] ?? 'general';
    final String normalized = namespace == 'language'
        ? 'language_${_tag(value)}'
        : _tag(value);
    if (normalized.isEmpty) continue;
    _tagOriginalByNormalized[normalized] = original;
    final List<String> bucket = tags.putIfAbsent(category, () => []);
    if (!bucket.contains(normalized)) bucket.add(normalized);
    if (namespace == 'artist') artist ??= value.trim();
  }
  return (tags: tags, artist: artist);
}

Post _comicPost({
  required int id,
  required String title,
  String? cover,
  Map<String, List<String>> tags = const {},
  String? artist,
  DateTime? createdAt,
  int score = 0,
  List<int> children = const [],
}) {
  final Post post = Post(
    id: id,
    file: cover,
    sample: cover,
    preview: cover,
    width: 0,
    height: 0,
    ext: 'avif',
    size: 0,
    variants: null,
    tags: tags,
    uploaderId: 0,
    uploaderName: artist,
    createdAt: createdAt ?? DateTime.fromMillisecondsSinceEpoch(0),
    updatedAt: null,
    score: score,
    vote: null,
    isDeleted: false,
    rating: Rating.e,
    favCount: 0,
    isFavorited: false,
    commentCount: 0,
    description: title,
    sources: [lionWebsiteDetailUrl(id)],
    pools: [id],
    relationships: Relationships(
      parentId: null,
      hasChildren: children.isNotEmpty,
      hasActiveChildren: children.isNotEmpty,
      children: children,
    ),
  );
  final Post? existing = _knownPosts[id];
  if (existing == null ||
      !isLionWebsitePartialPost(post) ||
      isLionWebsitePartialPost(existing)) {
    _knownPosts[id] = post;
  }
  return post;
}

/// One Meilisearch hit -> comic card, or null when
/// the work must not paint: no tags (bloqueo a
/// ciegas), hard-blocked tag/title, collection.
Post? parseLionWebsiteHit(Map<String, dynamic> hit) {
  final int? id = int.tryParse('${hit['id']}');
  if (id == null || _blockedIds.contains(id)) return null;
  if ('${hit['kind']}' == 'collection') return null;
  final List<dynamic> rawTags = hit['tags'] is List
      ? hit['tags'] as List<dynamic>
      : const [];
  final List<dynamic> adminTags = hit['admin_tags'] is List
      ? hit['admin_tags'] as List<dynamic>
      : const [];
  if (rawTags.isEmpty) return null;
  final mapped = _mapTags(rawTags);
  if (mapped.tags.isEmpty) return null;
  final String title = '${hit['title'] ?? ''}'.trim();
  final int? timestamp = int.tryParse('${hit['timestamp']}');
  final Post post = _comicPost(
    id: id,
    title: title.isEmpty ? 'LionWebsite #$id' : title,
    cover: hit['cover_image']?.toString(),
    tags: mapped.tags,
    artist: mapped.artist,
    createdAt: timestamp == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(timestamp * 1000),
    score: int.tryParse('${hit['reaction_positive_count']}') ?? 0,
  );
  if (_prohibited(post) ||
      adminTags.any((t) => lionWebsiteTagIsProhibited('$t'))) {
    _blockedIds.add(id);
    _knownPosts.remove(id);
    return null;
  }
  return post;
}

String lionWebsiteGuestError(int? status) =>
    'LionWebsite no cargó como guest'
    '${status == null ? '' : ' (respondió $status)'}'
    '. El sitio no tiene inicio de sesión en la app; '
    'revisa tu conexión y toca Try again.';

String? _searchToken;

Future<String?> _lionSearchToken(
  Dio dio, {
  CancelToken? cancelToken,
  bool refresh = false,
}) async {
  if (!refresh && _searchToken != null) return _searchToken;
  try {
    final Response<dynamic> response = await dio.get<dynamic>(
      '$lionWebsiteBaseUrl/api/search_token',
      options: Options(
        headers: const {
          'Accept': 'application/json',
          'Referer': '$lionWebsiteBaseUrl/',
        },
        validateStatus: (status) => status != null && status < 600,
      ),
      cancelToken: cancelToken,
    );
    final dynamic data = response.data;
    final String? token = data is Map && data['token'] is String
        ? data['token'] as String
        : null;
    if (token != null && token.isNotEmpty) _searchToken = token;
    _logger.info(
      'LionWebsite leg=search-token outcome='
      '${_searchToken == null ? 'missing' : 'ok'} '
      'status=${response.statusCode}',
    );
    return _searchToken;
  } on DioException catch (e) {
    if (CancelToken.isCancel(e)) rethrow;
    _logger.info(
      'LionWebsite leg=search-token outcome=failed '
      'status=${e.response?.statusCode}',
    );
    return _searchToken;
  }
}

Future<dynamic> _fetchJsonOnce(
  Dio dio,
  String method,
  String url, {
  Object? data,
  CancelToken? cancelToken,
  String? bearer,
}) async {
  try {
    final Response<dynamic> response = await dio.request<dynamic>(
      url,
      data: data,
      options: Options(
        method: method,
        headers: {
          'Accept': 'application/json',
          'Referer': '$lionWebsiteBaseUrl/',
          'Origin': lionWebsiteBaseUrl,
          if (bearer != null) 'Authorization': 'Bearer $bearer',
        },
        validateStatus: (status) => status != null && status < 600,
      ),
      cancelToken: cancelToken,
    );
    final int status = response.statusCode ?? 0;
    if (status >= 400) {
      _logger.info('LionWebsite leg=dio outcome=error status=$status');
      throw LionWebsiteException(
        lionWebsiteGuestError(status),
        statusCode: status,
      );
    }
    return response.data;
  } on DioException catch (e) {
    if (CancelToken.isCancel(e)) rethrow;
    _logger.info(
      'LionWebsite leg=dio outcome=error '
      'status=${e.response?.statusCode}',
    );
    throw LionWebsiteException(
      lionWebsiteGuestError(e.response?.statusCode),
      statusCode: e.response?.statusCode,
    );
  }
}

/// Meili legs carry the guest Bearer token from
/// `/api/search_token` (401 without it, verified
/// live); a 401 renews it once and retries. The
/// gallery API leg stays plain guest.
Future<dynamic> _fetchJson(
  Dio dio,
  String method,
  String url, {
  Object? data,
  CancelToken? cancelToken,
}) async {
  if (!url.contains('/meili/')) {
    return _fetchJsonOnce(
      dio,
      method,
      url,
      data: data,
      cancelToken: cancelToken,
    );
  }
  final String? token = await _lionSearchToken(dio, cancelToken: cancelToken);
  try {
    return await _fetchJsonOnce(
      dio,
      method,
      url,
      data: data,
      cancelToken: cancelToken,
      bearer: token,
    );
  } on LionWebsiteException catch (e) {
    if (e.statusCode != 401) rethrow;
    final String? fresh = await _lionSearchToken(
      dio,
      cancelToken: cancelToken,
      refresh: true,
    );
    return _fetchJsonOnce(
      dio,
      method,
      url,
      data: data,
      cancelToken: cancelToken,
      bearer: fresh,
    );
  }
}

/// Query -> Meilisearch body, HAR shape verbatim.
/// Home = updated sort, Hot (`order:rank|score|
/// favcount`) = reaction sort, `order:views` =
/// views sort (categories HAR). Namespaced tag
/// words search their value and filter exact after;
/// plain words are the site text search.
({
  Map<String, dynamic> body,
  List<String> exactTags,
  List<String> excludeTags,
  bool random,
})
lionWebsiteSearchBody(String tags, int page) {
  final List<String> words = tags
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  List<String> sort = const ['updated_at_sort:desc', 'timestamp:desc'];
  bool random = false;
  final List<String> queryWords = [];
  final List<String> exact = [];
  final List<String> exclude = [];
  for (final String word in words) {
    final String lower = word.toLowerCase();
    if (lower == 'order:rank' ||
        lower == 'order:score' ||
        lower == 'order:favcount') {
      sort = const [
        'reaction_score:desc',
        'reaction_positive_count:desc',
        'timestamp:desc',
      ];
    } else if (lower == 'order:views') {
      sort = const ['manual:desc', 'views_count:desc', 'timestamp:desc'];
    } else if (lower == 'order:random') {
      random = true;
    } else if (lower.startsWith('order:') ||
        lower.startsWith('rating:') ||
        lower.startsWith('pool:') ||
        lower.startsWith('fav:')) {
      continue;
    } else if (lower.startsWith('-') && word.length > 1) {
      exclude.add(_tag(word.substring(1).split(':').last));
    } else if (lower.contains(':')) {
      final String value = word.substring(word.indexOf(':') + 1);
      exact.add(_tag(value));
      queryWords.add(value.replaceAll('_', ' '));
    } else {
      queryWords.add(word.replaceAll('_', ' '));
    }
  }
  return (
    body: <String, dynamic>{
      'q': queryWords.join(' '),
      'limit': 20,
      'offset': (page - 1) * 20,
      'filter': 'kind != "collection"',
      'sort': sort,
    },
    exactTags: exact,
    excludeTags: exclude,
    random: random,
  );
}

/// Detail tag tap searches that exact tag.
String lionWebsiteTagSearchTag(String category, String tag) =>
    _tagOriginalByNormalized[tag] ?? 'tag:$tag';

bool _queryIsProhibited(String tags) => tags
    .trim()
    .split(RegExp(r'\s+'))
    .map((w) => w.replaceFirst(RegExp(r'^-?[^:]+:'), ''))
    .any(lionWebsiteTagIsProhibited);

Future<List<Post>> lionWebsiteSearch(
  Dio dio, {
  String tags = '',
  int page = 1,
  CancelToken? cancelToken,
}) async {
  if (_queryIsProhibited(tags) || tags.toLowerCase().contains('fav:me')) {
    // Guest-only: no account favourites exist here.
    _logger.info('LionWebsite leg outcome=empty-query page=$page posts=0');
    return const [];
  }
  final route = lionWebsiteSearchBody(tags, page);
  Map<String, dynamic> body = route.body;
  if (route.random && page == 1) {
    final dynamic first = await _fetchJson(
      dio,
      'POST',
      '$lionWebsiteBaseUrl/meili/indexes/galleries/search',
      data: body,
      cancelToken: cancelToken,
    );
    final int total = first is Map
        ? int.tryParse('${first['estimatedTotalHits']}') ?? 0
        : 0;
    if (total > 20) {
      body = {...body, 'offset': Random().nextInt(total - 20)};
    }
    _logger.info('LionWebsite leg outcome=random total=$total');
  } else if (route.random) {
    return const [];
  }
  final dynamic data = await _fetchJson(
    dio,
    'POST',
    '$lionWebsiteBaseUrl/meili/indexes/galleries/search',
    data: body,
    cancelToken: cancelToken,
  );
  final List<dynamic> hits = data is Map && data['hits'] is List
      ? data['hits'] as List<dynamic>
      : const [];
  int blocked = 0;
  int tagless = 0;
  List<Post> posts = [];
  for (final dynamic hit in hits) {
    if (hit is! Map) continue;
    final Map<String, dynamic> map = hit.cast<String, dynamic>();
    final List<dynamic> rawTags = map['tags'] is List
        ? map['tags'] as List<dynamic>
        : const [];
    if (rawTags.isEmpty) {
      tagless++;
      continue;
    }
    final Post? post = parseLionWebsiteHit(map);
    if (post == null) {
      blocked++;
      continue;
    }
    posts.add(post);
  }
  if (route.exactTags.isNotEmpty) {
    posts = [
      for (final Post p in posts)
        if (route.exactTags.every(p.allTags.contains)) p,
    ];
  }
  if (route.excludeTags.isNotEmpty) {
    posts = [
      for (final Post p in posts)
        if (!route.excludeTags.any(p.allTags.contains)) p,
    ];
  }
  if (route.random) posts.shuffle(Random());
  _logger.info(
    'LionWebsite leg outcome=${posts.isEmpty ? 'empty' : 'ok'} '
    'page=$page posts=${posts.length} hits=${hits.length} '
    'blocked=$blocked tagless=$tagless',
  );
  return posts;
}

/// Cold detail tags: the gallery API carries none,
/// so resolve them by searching the work's own
/// title and matching its id (proven text search).
Future<Post?> _resolveCard(
  Dio dio,
  int id,
  String title, {
  CancelToken? cancelToken,
}) async {
  final Post? known = _knownPosts[id];
  if (known != null && known.allTags.isNotEmpty) return known;
  if (title.trim().isEmpty) return null;
  for (int page = 1; page <= 3; page++) {
    final List<Post> found = await lionWebsiteSearch(
      dio,
      tags: title,
      page: page,
      cancelToken: cancelToken,
    );
    for (final Post p in found) {
      if (p.id == id) return p;
    }
    if (found.isEmpty) break;
  }
  return null;
}

Future<({Post post, List<Post> pages})> lionWebsiteDetail(
  Dio dio,
  int id, {
  CancelToken? cancelToken,
  bool preferCache = false,
}) async {
  final cached = _detailCache[id];
  if (preferCache && cached != null && cached.pages.isNotEmpty) {
    return cached;
  }
  if (_blockedIds.contains(id)) {
    throw UnsupportedError(prohibitedContentMessage);
  }
  try {
    final dynamic data = await _fetchJson(
      dio,
      'GET',
      '$lionWebsiteBaseUrl/api/gallery/$id',
      cancelToken: cancelToken,
    );
    final Map<String, dynamic> map = data is Map
        ? data.cast<String, dynamic>()
        : const {};
    final List<String> images = [
      if (map['media'] is List)
        for (final dynamic m in map['media'] as List<dynamic>)
          if (m is Map && m['url'] != null) '${m['url']}',
      if (map['images'] is List)
        for (final dynamic u in map['images'] as List<dynamic>) '$u',
    ];
    final List<String> pagesUrls = images.toSet().toList();
    final String title = '${map['title'] ?? ''}'.trim();
    final Post? card = await _resolveCard(
      dio,
      id,
      title,
      cancelToken: cancelToken,
    );
    if (card == null || card.allTags.isEmpty) {
      // Sin tags no se muestra: el bloqueo duro no
      // se derrota abriendo a ciegas.
      _logger.info(
        'LionWebsite leg outcome=detail-tagless pages=${pagesUrls.length}',
      );
      throw const LionWebsiteException(
        'LionWebsite no sirvió los tags de esta obra; '
        'sin tags no se abre. Toca Try again.',
      );
    }
    if (_prohibited(card)) {
      _blockedIds.add(id);
      _knownPosts.remove(id);
      throw UnsupportedError(prohibitedContentMessage);
    }
    final List<Post> pagePosts = [
      for (int i = 0; i < pagesUrls.length; i++)
        Post(
          id: lionWebsitePagePostId(id, i + 1),
          file: pagesUrls[i],
          sample: pagesUrls[i],
          preview: pagesUrls[i],
          width: 0,
          height: 0,
          ext: 'avif',
          size: 0,
          variants: null,
          tags: card.tags,
          uploaderId: 0,
          uploaderName: card.uploaderName,
          createdAt: card.createdAt,
          updatedAt: null,
          score: card.score,
          vote: null,
          isDeleted: false,
          rating: Rating.e,
          favCount: 0,
          isFavorited: false,
          commentCount: 0,
          description: '${card.description} — página ${i + 1}',
          sources: [lionWebsiteDetailUrl(id)],
          pools: [id],
          relationships: Relationships(
            parentId: id,
            hasChildren: false,
            hasActiveChildren: false,
            children: const [],
          ),
        ),
    ];
    for (final Post page in pagePosts) {
      _knownPosts[page.id] = page;
      _comicIdByPageId[page.id] = id;
    }
    final Post post = _comicPost(
      id: id,
      title: card.description,
      cover: pagesUrls.isEmpty ? card.preview : pagesUrls.first,
      tags: card.tags,
      artist: card.uploaderName,
      createdAt: card.createdAt,
      score: card.score,
      children: [for (final Post p in pagePosts) p.id],
    );
    final detail = (post: post, pages: pagePosts);
    if (pagePosts.isNotEmpty) _detailCache[id] = detail;
    _logger.info(
      'LionWebsite leg outcome=detail pages=${pagePosts.length} '
      'tags=${post.allTags.length} '
      'artist=${post.uploaderName != null}',
    );
    return detail;
  } on Object {
    if (cached != null && cached.pages.isNotEmpty) return cached;
    rethrow;
  }
}
