/// Yiff Party (§1280, Okami 2026-12-31; HAR servidos
/// 2026-12-30 por Drive: home/ai/hentai, genres,
/// artists/copyrights/characters/species, open
/// tag/artist/copyright/character/specie, search,
/// open post + upvote): image board furry adulto,
/// Gallery solo (posts sueltos, no Manga). Guest
/// probado por HAR (sin cookie): Home `/?page=N`,
/// tag/artista/personaje/copyright/especie todo
/// `/genre/<slug>/?page=N`, categorías
/// `/category/yiff-ai/`, búsqueda `/search/?q=` y
/// `/search/?tags=` (con `-tag` excluye), detalle
/// `/yiff/<slug>/` con objeto post + sidebar de tags
/// por categoría (Artists/Copyrights/Characters/
/// Species/Tags, 60–118 enlaces), autocomplete
/// `/api/tags/autocomplete/?q=` y upvote guest
/// `POST /api/posts/<slug>/react/` `{"type":"LIKE"}`.
/// Sin cuenta ni favorito probados: guest-only, sin
/// Sign in inventado, sin corazón local (Bookmarks);
/// el voto sí es del sitio (HAR). Premium blur
/// (`isPremium`, `/yiff-ai-premium/`) no se pinta ni
/// se desbloquea; ads nunca se cargan. NSFW siempre.
/// Bloqueo duro de menores: el listado no trae tags
/// por post (solo `facetTags` agregado), así que
/// cada card se enriquece desde su detalle antes de
/// pintar (patrón Nyiff §1188, con caché); detalle
/// sin tags no se muestra.
library;

import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';

const String yiffPartyBaseUrl = 'https://yiff-party.com';

final Logger _logger = Logger('YiffParty');

class YiffPartyException implements Exception {
  const YiffPartyException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

final Map<int, Post> _knownPosts = {};
final Map<int, String> _slugById = {};
final Map<String, int> _idBySlug = {};
final Map<int, Post> _detailCache = {};
final Set<int> _blockedIds = {};

Post? yiffPartyKnownPost(int id) => _knownPosts[id];
String? yiffPartySlugForId(int id) => _slugById[id];

/// A listing card carries no tags; the detail
/// fetches on open, never the seeded card.
bool isYiffPartyPartialPost(Post post) => post.allTags.isEmpty;

String _tag(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

/// §1280 hard block: minor tokens block outright in
/// this adult archive, token-exact.
const Set<String> _yiffMinorTokens = {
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

bool yiffPartyTagIsProhibited(String tag) => tag
    .toLowerCase()
    .split(RegExp(r'[^a-z0-9]+'))
    .any(_yiffMinorTokens.contains);

bool _prohibited(Post post) =>
    post.allTags.any(yiffPartyTagIsProhibited) ||
    yiffPartyTagIsProhibited(post.description) ||
    postIsProhibited(host: yiffPartyBaseUrl, post: post);

String yiffPartyDetailUrl(String slug) => '$yiffPartyBaseUrl/yiff/$slug/';

String _extOf(String? url, {bool animated = false}) {
  final String path = (url ?? '').split('?').first.toLowerCase();
  for (final String ext in ['mp4', 'webm', 'gif', 'webp', 'png', 'jpg']) {
    if (path.endsWith('.$ext')) return ext == 'jpg' ? 'jpg' : ext;
  }
  return animated ? 'gif' : 'webp';
}

Post _post({
  required int id,
  required String slug,
  required String title,
  String? file,
  String? sample,
  String? preview,
  int width = 0,
  int height = 0,
  bool animated = false,
  Map<String, List<String>> tags = const {},
  String? artist,
  int score = 0,
}) {
  final Post post = Post(
    id: id,
    file: file,
    sample: sample ?? file,
    preview: preview ?? sample ?? file,
    width: width,
    height: height,
    ext: _extOf(file, animated: animated),
    size: 0,
    variants: null,
    tags: tags,
    uploaderId: 0,
    uploaderName: artist,
    createdAt: DateTime.fromMillisecondsSinceEpoch(0),
    updatedAt: null,
    score: score,
    vote: null,
    isDeleted: false,
    rating: Rating.e,
    favCount: 0,
    isFavorited: false,
    commentCount: 0,
    description: title,
    sources: [yiffPartyDetailUrl(slug)],
    pools: null,
    relationships: const Relationships(
      parentId: null,
      hasChildren: false,
      hasActiveChildren: false,
      children: [],
    ),
  );
  _slugById[id] = slug;
  _idBySlug[slug] = id;
  final Post? existing = _knownPosts[id];
  if (existing == null ||
      !isYiffPartyPartialPost(post) ||
      isYiffPartyPartialPost(existing)) {
    _knownPosts[id] = post;
  }
  return post;
}

final RegExp _cardPattern = RegExp(
  r'"href":"/yiff/([a-z0-9\-]+)/","className":"card-link"'
  r',"aria-label":"((?:[^"\\]|\\.)*)","children":\[\["\$","\$L\w+",null,'
  r'\{"postId":(\d+),"isPremium":(true|false),'
  r'"realUrl":"((?:[^"\\]|\\.)*)"',
);

String _unescape(String value) {
  try {
    return jsonDecode('"$value"') as String;
  } on Object {
    return value;
  }
}

/// Listing cards from the RSC/HTML payload: slug,
/// postId, premium flag, thumb, title. Premium
/// blur cards never paint (no desbloquear).
({List<Post> cards, int premium}) parseYiffPartyList(String body) {
  final Map<int, Post> cards = {};
  int premium = 0;
  for (final RegExpMatch m in _cardPattern.allMatches(body)) {
    final String slug = m.group(1)!;
    final String title = _unescape(m.group(2)!);
    final int id = int.parse(m.group(3)!);
    if (m.group(4) == 'true') {
      premium++;
      continue;
    }
    if (_blockedIds.contains(id) || cards.containsKey(id)) continue;
    if (yiffPartyTagIsProhibited(slug) || yiffPartyTagIsProhibited(title)) {
      _blockedIds.add(id);
      continue;
    }
    cards[id] = _post(
      id: id,
      slug: slug,
      title: title,
      file: _unescape(m.group(5)!),
      preview: _unescape(m.group(5)!),
    );
  }
  return (cards: cards.values.toList(), premium: premium);
}

const Map<String, String> _categoryByClass = {
  't-ar': 'artist',
  't-co': 'copyright',
  't-ch': 'character',
  't-sp': 'species',
  't-ge': 'general',
  't-me': 'meta',
};

final RegExp _sidebarTagPattern = RegExp(
  r'"href":"/genre/([a-z0-9\-]+)/","prefetch":false,'
  r'"title":"((?:[^"\\]|\\.)*)","className":"min-w-0 truncate '
  r'hover:underline (t-[a-z]+)"',
);

/// Detail: post object (media, likes, dimensions)
/// plus the categorized sidebar tags — the complete
/// tag set the hard block needs.
Post parseYiffPartyDetail(String body, String slug) {
  final RegExpMatch? head = RegExp(
    r'"post":\{"id":(\d+),"slug":"([a-z0-9\-]+)",'
    r'"title":"((?:[^"\\]|\\.)*)","isPremium":(true|false),'
    r'"isAnimated":(true|false),'
    r'"featuredImage":"((?:[^"\\]|\\.)*)",'
    r'"displayImage":"((?:[^"\\]|\\.)*)",'
    r'"thumbnailUrl":"((?:[^"\\]|\\.)*)"',
  ).firstMatch(body);
  if (head == null) {
    throw const YiffPartyException(
      'Yiff Party no sirvió el detalle de este post. '
      'Toca Try again.',
    );
  }
  if (head.group(4) == 'true') {
    throw const YiffPartyException(
      'Este post es Premium en Yiff Party; no se '
      'desbloquea en la app.',
    );
  }
  final int id = int.parse(head.group(1)!);
  final String postSlug = head.group(2)!;
  final String title = _unescape(head.group(3)!);
  final bool animated = head.group(5) == 'true';
  final String featured = _unescape(head.group(6)!);
  final String display = _unescape(head.group(7)!);
  final String thumb = _unescape(head.group(8)!);
  final int width =
      int.tryParse(
        RegExp(r'"imageWidth":(\d+)').firstMatch(body)?.group(1) ?? '',
      ) ??
      0;
  final int height =
      int.tryParse(
        RegExp(r'"imageHeight":(\d+)').firstMatch(body)?.group(1) ?? '',
      ) ??
      0;
  final int likes =
      int.tryParse(
        RegExp(r'"likeCount":(\d+)').firstMatch(body)?.group(1) ?? '',
      ) ??
      0;

  final Map<String, List<String>> tags = {};
  String? artist;
  for (final RegExpMatch m in _sidebarTagPattern.allMatches(body)) {
    final String tagSlug = m.group(1)!;
    final String category = _categoryByClass[m.group(3)] ?? 'general';
    final String normalized = _tag(tagSlug);
    if (normalized.isEmpty) continue;
    final List<String> bucket = tags.putIfAbsent(category, () => []);
    if (!bucket.contains(normalized)) bucket.add(normalized);
    if (category == 'artist' &&
        artist == null &&
        normalized != 'conditional_dnp' &&
        normalized != 'unknown_artist' &&
        normalized != 'anonymous_artist') {
      artist = _unescape(m.group(2)!);
    }
  }
  // Fallback: the post object's own tag list when
  // the sidebar shape drifts.
  if (tags.isEmpty) {
    final RegExpMatch? tagList = RegExp(
      r'"tags":\[((?:\{"slug":"[a-z0-9\-]+","name":"(?:[^"\\]|\\.)*"\},?)+)\]',
    ).firstMatch(body);
    if (tagList != null) {
      for (final RegExpMatch m in RegExp(
        r'"slug":"([a-z0-9\-]+)"',
      ).allMatches(tagList.group(1)!)) {
        final String normalized = _tag(m.group(1)!);
        final List<String> bucket = tags.putIfAbsent('general', () => []);
        if (!bucket.contains(normalized)) bucket.add(normalized);
      }
    }
  }
  return _post(
    id: id,
    slug: postSlug,
    title: title,
    file: featured,
    sample: display,
    preview: thumb,
    width: width,
    height: height,
    animated: animated,
    tags: tags,
    artist: artist,
    score: likes,
  );
}

String yiffPartyGuestError(int? status) =>
    'Yiff Party no cargó como guest'
    '${status == null ? '' : ' (respondió $status)'}'
    '. Revisa tu conexión y toca Try again.';

Future<String> _fetchBody(
  Dio dio,
  String url, {
  CancelToken? cancelToken,
}) async {
  try {
    // HAR form: Next.js RSC payload (`RSC: 1` +
    // `?_rsc`). Plain HTML embeds the same flight
    // data escaped, which the card/detail parsers
    // do not match.
    final String rscUrl = url.contains('_rsc')
        ? url
        : '$url${url.contains('?') ? '&' : '?'}_rsc';
    final Response<dynamic> response = await dio.get<dynamic>(
      rscUrl,
      options: Options(
        responseType: ResponseType.plain,
        headers: const {
          'Accept': 'text/x-component',
          'RSC': '1',
          'Referer': '$yiffPartyBaseUrl/',
        },
        validateStatus: (status) => status != null && status < 600,
      ),
      cancelToken: cancelToken,
    );
    final int status = response.statusCode ?? 0;
    final String body = response.data?.toString() ?? '';
    if (status >= 400 || body.isEmpty) {
      _logger.info('YiffParty leg=dio outcome=error status=$status');
      throw YiffPartyException(
        yiffPartyGuestError(status == 0 ? null : status),
        statusCode: status == 0 ? null : status,
      );
    }
    return body;
  } on DioException catch (e) {
    if (CancelToken.isCancel(e)) rethrow;
    _logger.info(
      'YiffParty leg=dio outcome=error '
      'status=${e.response?.statusCode}',
    );
    throw YiffPartyException(
      yiffPartyGuestError(e.response?.statusCode),
      statusCode: e.response?.statusCode,
    );
  }
}

Future<Post> yiffPartyDetail(
  Dio dio,
  String slug, {
  CancelToken? cancelToken,
}) async {
  final int? knownId = _idBySlug[slug];
  if (knownId != null && _blockedIds.contains(knownId)) {
    throw UnsupportedError(prohibitedContentMessage);
  }
  final Post? cached = knownId == null ? null : _detailCache[knownId];
  if (cached != null) return cached;
  final String body = await _fetchBody(
    dio,
    yiffPartyDetailUrl(slug),
    cancelToken: cancelToken,
  );
  final Post post = parseYiffPartyDetail(body, slug);
  if (post.allTags.isEmpty) {
    _logger.info('YiffParty leg outcome=detail-tagless');
    throw const YiffPartyException(
      'Yiff Party no sirvió los tags de este post; '
      'sin tags no se abre. Toca Try again.',
    );
  }
  if (_prohibited(post)) {
    _blockedIds.add(post.id);
    _knownPosts.remove(post.id);
    throw UnsupportedError(prohibitedContentMessage);
  }
  _detailCache[post.id] = post;
  _logger.info(
    'YiffParty leg outcome=detail tags=${post.allTags.length} '
    'artist=${post.uploaderName != null} ext=${post.ext}',
  );
  return post;
}

/// Enrich tagless cards from their detail before
/// painting (8 workers, cached): prohibited and
/// tagless drop, a failed detail keeps the card
/// unknown and opening it still blocks (Nyiff
/// §1188 pattern). This is the per-card cost the
/// HAR analysis named; the cache makes scroll back
/// free.
Future<List<Post>> _enrichCards(
  Dio dio,
  List<Post> cards, {
  CancelToken? cancelToken,
}) async {
  final List<Post?> out = List.filled(cards.length, null);
  int next = 0;
  int blocked = 0;
  int unknown = 0;
  int tagless = 0;
  Future<void> worker() async {
    while (next < cards.length) {
      final int i = next++;
      final Post card = cards[i];
      if (_blockedIds.contains(card.id)) {
        blocked++;
        continue;
      }
      final Post? cached = _detailCache[card.id];
      if (cached != null) {
        out[i] = cached;
        continue;
      }
      final String? slug = _slugById[card.id];
      if (slug == null) {
        unknown++;
        out[i] = card;
        continue;
      }
      try {
        out[i] = await yiffPartyDetail(dio, slug, cancelToken: cancelToken);
      } on Object catch (e) {
        if (e is UnsupportedError) {
          blocked++;
        } else if (e is YiffPartyException && e.message.contains('sin tags')) {
          tagless++;
        } else {
          unknown++;
          out[i] = card;
        }
      }
    }
  }

  final int workers = cards.length < 8 ? cards.length : 8;
  await Future.wait([for (int w = 0; w < workers; w++) worker()]);
  _logger.info(
    'YiffParty leg outcome=enrich cards=${cards.length} '
    'blocked=$blocked tagless=$tagless unknown=$unknown',
  );
  return [for (final Post? p in out) ?p];
}

/// Listing route: empty = Home, one tag word =
/// `/genre/<slug>/` (tag/artist/character/
/// copyright/species all live there), several words
/// or exclusions = `/search/?tags=`, `category:<x>`
/// = `/category/<x>/`. Hot has no verified sort
/// route in the HAR, never invented: it reads Home.
({String url, bool random}) yiffPartyListRoute(String tags, int page) {
  final List<String> words = tags
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  bool random = false;
  final List<String> slugs = [];
  final List<String> excluded = [];
  String? category;
  for (final String word in words) {
    final String lower = word.toLowerCase();
    if (lower == 'order:random') {
      random = true;
    } else if (lower.startsWith('order:') ||
        lower.startsWith('rating:') ||
        lower.startsWith('pool:') ||
        lower.startsWith('fav:')) {
      continue;
    } else if (lower.startsWith('category:')) {
      category = _tag(word.substring('category:'.length)).replaceAll('_', '-');
    } else if (lower.startsWith('-') && word.length > 1) {
      excluded.add(
        _tag(word.substring(1).split(':').last).replaceAll('_', '-'),
      );
    } else if (lower.contains(':')) {
      slugs.add(
        _tag(word.substring(word.indexOf(':') + 1)).replaceAll('_', '-'),
      );
    } else {
      slugs.add(_tag(word).replaceAll('_', '-'));
    }
  }
  final String pageQuery = page > 1 ? '?page=$page' : '';
  if (category != null && slugs.isEmpty) {
    return (
      url: '$yiffPartyBaseUrl/category/$category/$pageQuery',
      random: random,
    );
  }
  if (slugs.length == 1 && excluded.isEmpty) {
    return (
      url: '$yiffPartyBaseUrl/genre/${slugs.first}/$pageQuery',
      random: random,
    );
  }
  if (slugs.isEmpty && excluded.isEmpty) {
    return (url: '$yiffPartyBaseUrl/$pageQuery', random: random);
  }
  final String tagQuery = [
    ...slugs,
    for (final String e in excluded) '-$e',
  ].join(' ');
  return (
    url:
        '$yiffPartyBaseUrl/search/?tags=${Uri.encodeQueryComponent(tagQuery)}'
        '${page > 1 ? '&page=$page' : ''}',
    random: random,
  );
}

/// Detail tag tap searches the genre page, every
/// category alike.
String yiffPartyTagSearchTag(String category, String tag) => 'tag:$tag';

bool _queryIsProhibited(String tags) => tags
    .trim()
    .split(RegExp(r'\s+'))
    .map((w) => w.replaceFirst(RegExp(r'^-?[^:]+:'), ''))
    .any(yiffPartyTagIsProhibited);

Future<List<Post>> yiffPartySearch(
  Dio dio, {
  String tags = '',
  int page = 1,
  CancelToken? cancelToken,
}) async {
  if (_queryIsProhibited(tags) || tags.toLowerCase().contains('fav:me')) {
    _logger.info('YiffParty leg outcome=empty-query page=$page posts=0');
    return const [];
  }
  final route = yiffPartyListRoute(tags, page);
  String url = route.url;
  if (route.random && page == 1) {
    url = '$yiffPartyBaseUrl/?page=${1 + Random().nextInt(50)}';
  } else if (route.random) {
    return const [];
  }
  final String body = await _fetchBody(dio, url, cancelToken: cancelToken);
  final parsed = parseYiffPartyList(body);
  if (parsed.cards.isEmpty && tags.trim().isEmpty && page == 1) {
    throw YiffPartyException(yiffPartyGuestError(null));
  }
  List<Post> posts = await _enrichCards(
    dio,
    parsed.cards,
    cancelToken: cancelToken,
  );
  if (route.random) posts.shuffle(Random());
  _logger.info(
    'YiffParty leg outcome=${posts.isEmpty ? 'empty' : 'ok'} '
    'page=$page posts=${posts.length} premium=${parsed.premium}',
  );
  return posts;
}

/// Guest upvote, HAR form verbatim. Downvote was
/// not captured, never invented.
Future<int> yiffPartyUpvote(Dio dio, int postId) async {
  final String? slug = _slugById[postId];
  if (slug == null) {
    throw const YiffPartyException(
      'Abre el post primero para votar en Yiff Party.',
    );
  }
  try {
    final Response<dynamic> response = await dio.post<dynamic>(
      '$yiffPartyBaseUrl/api/posts/$slug/react/',
      data: {'type': 'LIKE'},
      options: Options(
        headers: {
          'Accept': 'application/json',
          'Origin': yiffPartyBaseUrl,
          'Referer': '$yiffPartyBaseUrl/yiff/$slug/',
        },
        validateStatus: (status) => status != null && status < 600,
      ),
    );
    final int status = response.statusCode ?? 0;
    final dynamic data = response.data;
    final int likes = data is Map
        ? int.tryParse('${data['likeCount']}') ?? -1
        : -1;
    _logger.info(
      'YiffParty leg=upvote outcome='
      '${status < 400 && likes >= 0 ? 'ok' : 'failed'} status=$status',
    );
    if (status >= 400 || likes < 0) {
      throw YiffPartyException(yiffPartyGuestError(status));
    }
    return likes;
  } on DioException catch (e) {
    _logger.info(
      'YiffParty leg=upvote outcome=failed '
      'status=${e.response?.statusCode}',
    );
    throw YiffPartyException(
      yiffPartyGuestError(e.response?.statusCode),
      statusCode: e.response?.statusCode,
    );
  }
}
