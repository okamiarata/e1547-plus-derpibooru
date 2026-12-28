/// Hanimu (§1097, Okami 2026-12-27 HARs): adult
/// manga/doujinshi archive, Manga/Series face here
/// (the Streaming video face is its own round; the
/// faces never mix). hanimu.tv — not hanime.tv.
/// HAR proves guest reads over the site's own JSON
/// API (`X-Hea: 1` header, same-origin cookie when
/// signed in): list `GET /api/manga?sort=new|popular
/// &n=48&o=<offset>[&q=][&tag=]`, detail
/// `GET /api/manga/<hash>` with reader pages, tags
/// `GET /api/manga/tags`, session `GET /api/me`
/// (guest answers a null user, signed-in names
/// `user.username`). Login is `/signin` (username +
/// password and Google OAuth), captured as an
/// optional website session; no API key invented.
/// Manga has no account favourite/like/history:
/// no heart, Bookmarks instead, no invented sync.
/// NSFW always, read-only.
///
/// Hard prohibited block, no unlock: list rows carry
/// no tags, so every card is enriched from its
/// detail (pool of eight, cached by hash, bounded
/// timeout) before it paints and filters on the
/// real tags/description/title. A detail that fails
/// leaves the card unknown (TMOHentai §1033
/// precedent); opening it still blocks.
library;

import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';

final _logger = Logger('Hanimu');

const String hanimuBaseUrl = 'https://hanimu.tv';

class HanimuException implements Exception {
  const HanimuException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Synthetic stable id for a registry key
/// (`manga:<hash>` work, `page:<hash>:<n>` page),
/// FNV-1a like BatCave §1011. A work id is never
/// decoded as a page (§1096): a page is only a page
/// when the registry knows its key/parent.
int hanimuId(String key) {
  int hash = 0x811c9dc5;
  for (final int unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash == 0 ? 1 : hash;
}

final Map<int, String> _keyById = {};
final Map<int, Post> _knownPosts = {};

/// Full detail by work hash (pool reuse, pattern
/// nhentai §1034). Never holds a prohibited work.
final Map<String, ({Post post, List<Post> pages})> _knownDetails = {};

/// Enrichment metadata by work hash: the detail post
/// a list card merged with, and hashes proven
/// prohibited so a later listing drops them without
/// a request.
final Map<String, Post> _detailMetaByHash = {};
final Set<String> _prohibitedHashes = {};

void registerHanimuPost(Post post, String key) {
  // A re-parsed list card (no tags, no children)
  // must never overwrite the detail already known
  // for that id (nhentai §1086 pattern).
  final Post? existing = _knownPosts[post.id];
  if (existing != null &&
      isHanimuPartialPost(post) &&
      !isHanimuPartialPost(existing)) {
    return;
  }
  _keyById[post.id] = key;
  _knownPosts[post.id] = post;
}

String? hanimuKeyForId(int id) => _keyById[id];
Post? hanimuKnownPost(int id) => _knownPosts[id];

/// Work hash behind a registered id, work or page;
/// null when the registry does not know the id.
String? hanimuHashForId(int id) {
  final String? key = _keyById[id];
  if (key == null) return null;
  if (key.startsWith('manga:')) return key.substring(6);
  if (key.startsWith('page:')) {
    final String rest = key.substring(5);
    final int colon = rest.lastIndexOf(':');
    return colon > 0 ? rest.substring(0, colon) : null;
  }
  return null;
}

/// Whether [id] is a registered reader page (never
/// guessed from the id's shape, §1096).
bool hanimuIsPageId(int id) => _keyById[id]?.startsWith('page:') ?? false;

/// Whether [hash] was already proven prohibited in
/// this run (enrichment/detail), so no surface
/// re-reads it as content.
bool hanimuHashProhibited(String hash) => _prohibitedHashes.contains(hash);

/// A list card is a partial: list rows carry no
/// tags, and even an enriched card has no reader
/// children of its own in the grid cache — opening
/// it must fetch (or reuse) the detail, never paint
/// the card as the full post. A loaded detail (known
/// detail post, or a page child) is not a partial,
/// so a work with pages but no tags never skeletons
/// forever (nhentai §1090).
bool isHanimuPartialPost(Post post) {
  if (post.relationships.parentId != null) return false;
  // §1122 (Okami 2026-12-28 00:32 CST teléfono
  // Streaming, barra reproduciendo el episodio y
  // detalle «That Hanimu manga is not loaded yet»):
  // only a Manga card is partial. A Streaming/Video
  // episode or series folder opens as the synthetic
  // playlist post (negative id, /embed//hentai/ or
  // fluffy-hanimu:// source, no children); calling
  // it partial sent its detail to the Manga loader,
  // which knows no such id, and the episode never
  // painted. The two faces never mix (§1097, the
  // HentaiDB §1107 pattern). A Manga card is known
  // by its registered manga:/page: key or its
  // canonical /manga/ source (cold Status/Downloads
  // reconstructions keep that source, §1119/§1121).
  if (post.id <= 0) return false;
  if (hanimuHashForId(post.id) == null) {
    final String source = post.sources.firstOrNull ?? '';
    final Uri? uri = Uri.tryParse(source);
    final List<String> seg =
        (uri?.path ?? source).split('/').where((e) => e.isNotEmpty).toList();
    if (uri?.scheme == 'fluffy-hanimu' ||
        seg.isEmpty ||
        seg.first != 'manga') {
      return false;
    }
  }
  final String? hash = hanimuHashForId(post.id);
  if (hash != null && identical(_knownDetails[hash]?.post, post)) {
    return false;
  }
  return post.allTags.isEmpty || post.relationships.children.isEmpty;
}

String _tag(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

List<String> _tagList(Iterable<String> values) {
  final List<String> tags = [];
  for (final String value in values) {
    final String tag = _tag(value);
    if (tag.isNotEmpty && !tags.contains(tag)) tags.add(tag);
  }
  return tags;
}

/// String fields arrive as strings on most rows and
/// as `{name: ...}` objects on some taxonomy lists;
/// read both, invent neither.
List<String> _names(Object? value) {
  if (value is String) {
    return value.trim().isEmpty ? const [] : [value.trim()];
  }
  if (value is! List) return const [];
  final List<String> names = [];
  for (final Object? item in value) {
    final String name = switch (item) {
      final String text => text.trim(),
      final Map map =>
        (map['name'] ?? map['title'] ?? map['label'] ?? '').toString().trim(),
      _ => '',
    };
    if (name.isNotEmpty && !names.contains(name)) names.add(name);
  }
  return names;
}

String _text(Object? value) => value?.toString().trim() ?? '';

int? _int(Object? value) => switch (value) {
  final num n => n.toInt(),
  final String text => int.tryParse(text.trim()),
  _ => null,
};

String _ext(String? url) {
  final String path = Uri.tryParse(url ?? '')?.path.toLowerCase() ?? '';
  final RegExpMatch? match = RegExp(r'\.([a-z0-9]{2,5})$').firstMatch(path);
  return match?.group(1) ?? 'avif';
}

bool _prohibited(Post post) =>
    postIsProhibited(host: hanimuBaseUrl, post: post);

String _canonical(String slug, String hash) =>
    '$hanimuBaseUrl/manga/${slug.isEmpty ? hash : slug}';

Post _cardPost(Map<String, dynamic> row) {
  final String hash = _text(row['k']);
  final String slug = _text(row['s']);
  final String title = _text(row['t']).isEmpty ? 'Hanimu' : _text(row['t']);
  final String artist = _text(row['a']);
  final String cover = _text(row['c']);
  final int id = hanimuId('manga:$hash');
  final Post post = Post(
    id: id,
    file: cover.isEmpty ? null : cover,
    sample: cover.isEmpty ? null : cover,
    preview: cover.isEmpty ? null : cover,
    width: 0,
    height: 0,
    ext: _ext(cover),
    size: 0,
    variants: null,
    // List rows carry no tags (§1097 HAR): the card
    // is a partial until enrichment/detail.
    tags: const {},
    uploaderId: 0,
    uploaderName: artist.isEmpty ? null : artist,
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
    sources: [_canonical(slug, hash)],
    pools: [id],
    relationships: const Relationships(
      parentId: null,
      hasChildren: true,
      hasActiveChildren: true,
      children: [],
    ),
  );
  registerHanimuPost(post, 'manga:$hash');
  return post;
}

/// List rows (`{total, rows: [...]}`): a card whose
/// own title already carries a minor signal never
/// paints; the rest enrich before painting.
List<Post> parseHanimuMangaList(Object? data) {
  final List<dynamic> rows = switch (data) {
    final Map map => (map['rows'] as List?) ?? const [],
    final List list => list,
    _ => const [],
  };
  final List<Post> posts = [];
  final Set<int> seen = {};
  for (final dynamic row in rows) {
    if (row is! Map) continue;
    final Map<String, dynamic> map = Map<String, dynamic>.from(row);
    if (_text(map['k']).isEmpty) continue;
    final Post post = _cardPost(map);
    if (_prohibitedHashes.contains(_text(map['k']))) continue;
    if (_prohibited(post)) {
      _prohibitedHashes.add(_text(map['k']));
      continue;
    }
    if (seen.add(post.id)) posts.add(post);
  }
  return posts;
}

/// Detail: tags/artist/parodies, cover and reader
/// pages in order. `more` rows register as cards
/// for later resolution; they are not children.
({Post post, List<Post> pages}) parseHanimuMangaDetail(Object? data) {
  final Map<String, dynamic> map = data is Map
      ? Map<String, dynamic>.from(data)
      : const {};
  final String hash = _text(map['k']);
  final String slug = _text(map['s']);
  final String title = _text(map['t']).isEmpty ? 'Hanimu' : _text(map['t']);
  final String cover = _text(map['c']);
  final List<String> artists = _names(map['artists']);
  final String artist = _text(map['a']);
  if (artist.isNotEmpty && !artists.contains(artist)) {
    artists.insert(0, artist);
  }
  final Map<String, List<String>> tags = {
    'general': _tagList(_names(map['tags'])),
    if (artists.isNotEmpty) 'artist': _tagList(artists),
    if (_names(map['parodies']).isNotEmpty)
      'copyright': _tagList(_names(map['parodies'])),
  };
  final int id = hanimuId('manga:$hash');
  final String canonical = _canonical(slug, hash);
  final List<String> pageUrls = [
    for (final Object? page in (map['pages'] as List?) ?? const [])
      if (_text(page).isNotEmpty) _text(page),
  ];
  final List<Post> pages = [
    for (int i = 0; i < pageUrls.length; i++)
      Post(
        id: hanimuId('page:$hash:${i + 1}'),
        file: pageUrls[i],
        sample: pageUrls[i],
        preview: pageUrls[i],
        width: 0,
        height: 0,
        ext: _ext(pageUrls[i]),
        size: 0,
        variants: null,
        tags: tags,
        uploaderId: 0,
        uploaderName: artists.firstOrNull,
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
        sources: [canonical],
        pools: [id],
        relationships: Relationships(
          parentId: id,
          hasChildren: false,
          hasActiveChildren: false,
          children: const [],
        ),
      ),
  ];
  for (int i = 0; i < pages.length; i++) {
    registerHanimuPost(pages[i], 'page:$hash:${i + 1}');
  }
  final String synopsis = _text(map['d']);
  final List<String> aliases = _names(map['al']);
  final String description = [
    title,
    if (synopsis.isNotEmpty) synopsis,
    if (aliases.isNotEmpty) 'También: ${aliases.join(', ')}',
  ].join('\n');
  final int? year = _int(map['y']);
  final DateTime created =
      DateTime.tryParse(_text(map['pd'])) ??
      (year != null && year > 0
          ? DateTime(year)
          : DateTime.fromMillisecondsSinceEpoch(0));
  final Post post = Post(
    id: id,
    file: cover.isEmpty ? pages.firstOrNull?.file : cover,
    sample: cover.isEmpty ? pages.firstOrNull?.sample : cover,
    preview: cover.isEmpty ? pages.firstOrNull?.preview : cover,
    width: 0,
    height: 0,
    ext: _ext(cover.isEmpty ? pages.firstOrNull?.file : cover),
    size: 0,
    variants: null,
    tags: tags,
    uploaderId: 0,
    uploaderName: artists.firstOrNull,
    createdAt: created,
    updatedAt: null,
    score: 0,
    vote: null,
    isDeleted: false,
    rating: Rating.e,
    favCount: 0,
    isFavorited: false,
    commentCount: 0,
    description: description,
    sources: [canonical],
    pools: [id],
    relationships: Relationships(
      parentId: null,
      hasChildren: pages.isNotEmpty,
      hasActiveChildren: pages.isNotEmpty,
      children: [for (final Post p in pages) p.id],
    ),
  );
  registerHanimuPost(post, 'manga:$hash');
  for (final dynamic row in (map['more'] as List?) ?? const []) {
    if (row is Map) _cardPost(Map<String, dynamic>.from(row));
  }
  final detail = (post: post, pages: pages);
  if (hash.isNotEmpty && !_prohibited(post)) {
    _knownDetails[hash] = detail;
    _detailMetaByHash[hash] = post;
  }
  return detail;
}

/// Categories from `GET /api/manga/tags`
/// (`{tags: [{name, n}]}`): real site tags, most
/// used first; a prohibited tag is never a
/// navigable category.
List<({String name, String query})> parseHanimuCategories(Object? data) {
  final List<dynamic> rows = switch (data) {
    final Map map => (map['tags'] as List?) ?? const [],
    final List list => list,
    _ => const [],
  };
  final List<({String name, int count})> tags = [];
  for (final dynamic row in rows) {
    if (row is! Map) continue;
    final String name = _text(row['name']);
    if (name.isEmpty || isProhibitedTag(name)) continue;
    tags.add((name: name, count: _int(row['n']) ?? 0));
  }
  tags.sort((a, b) => b.count.compareTo(a.count));
  return [
    for (final tag in tags) (name: tag.name, query: 'tag:${_tag(tag.name)}'),
  ];
}

/// `/api/me` proof: signed-in names `user.username`;
/// guest answers a null user (§1097 HAR).
bool hanimuMeSignedIn(Object? data) {
  final Object? decoded = data is String ? _jsonBody(data) : data;
  if (decoded is! Map) return false;
  final Object? user = decoded['user'];
  if (user is! Map) return false;
  return _text(user['username']).isNotEmpty;
}

Object? _jsonBody(String text) {
  try {
    return jsonDecode(text);
  } on Object {
    return null;
  }
}

/// §1097 session proof from captured cookies, the
/// aniPmSessionAuthenticated/hentaiHavenSession-
/// Authenticated signature: `GET /api/me` with the
/// cookie, `X-Hea: 1` and Referer; true only when
/// the answer names a username. Guest cookies stay
/// opaque; nothing saves itself.
Future<bool> hanimuSessionAuthenticated(
  Map<String, String> cookies, {
  Dio? dio,
}) async {
  if (cookies.isEmpty) return false;
  try {
    final Dio client =
        dio ??
        Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 12),
            receiveTimeout: const Duration(seconds: 15),
            headers: {'User-Agent': browserUserAgentForPlatform},
          ),
        );
    final Response<Object?> status = await client.get<Object?>(
      '$hanimuBaseUrl/api/me',
      options: Options(
        headers: {
          'Cookie': cookies.entries
              .map((e) => '${e.key}=${e.value}')
              .join('; '),
          'X-Hea': '1',
          'Referer': '$hanimuBaseUrl/',
          'Accept': 'application/json',
        },
      ),
    );
    return hanimuMeSignedIn(status.data);
  } on Object {
    return false;
  }
}

/// The saved website-session cookie, any
/// capitalization (pattern nhentai §1049).
String? hanimuSessionCookie(Map<String, String>? headers) {
  if (headers == null) return null;
  for (final entry in headers.entries) {
    if (entry.key.toLowerCase() == 'cookie' && entry.value.trim().isNotEmpty) {
      return entry.value;
    }
  }
  return null;
}

/// Split a query into terms, keeping quoted phrases
/// (`tag:"full color"`) whole.
List<String> _terms(String tags) {
  final List<String> terms = [];
  final StringBuffer current = StringBuffer();
  bool quoted = false;
  for (final int rune in tags.runes) {
    final String char = String.fromCharCode(rune);
    if (char == '"') {
      quoted = !quoted;
    } else if (!quoted && char.trim().isEmpty) {
      if (current.isNotEmpty) terms.add(current.toString());
      current.clear();
    } else {
      current.write(char);
    }
  }
  if (current.isNotEmpty) terms.add(current.toString());
  return terms;
}

/// A positive query naming a minor signal answers
/// empty, never the category. Negated exclusions
/// stay harmless.
bool hanimuQueryProhibited(String tags) {
  for (final String term in _terms(tags.trim())) {
    if (term.startsWith('-')) continue;
    final int colon = term.indexOf(':');
    final String value = colon > 0 ? term.substring(colon + 1) : term;
    if (isProhibitedTag(value.replaceAll('_', ' '))) return true;
  }
  return false;
}

/// Query translation (HAR routes only): empty =
/// Home `sort=new`, `order:score` = Hot
/// `sort=popular`, `tag:<x>` = `tag=`, plain text
/// (and `artist:`/`parody:` taps) = `q=`. Null when
/// the query names a prohibited tag.
Map<String, dynamic>? hanimuSearchQuery(String tags, int page) {
  if (hanimuQueryProhibited(tags)) return null;
  String sort = 'new';
  String? tag;
  final List<String> text = [];
  for (final String term in _terms(tags.trim())) {
    final String lower = term.toLowerCase();
    if (lower == 'order:rank' ||
        lower == 'order:score' ||
        lower == 'order:favcount' ||
        lower == 'order:popular') {
      sort = 'popular';
    } else if (lower.startsWith('order:') ||
        lower.startsWith('rating:') ||
        lower.startsWith('pool:')) {
      continue;
    } else if (lower.startsWith('tag:')) {
      final String value = term.substring(4).replaceAll('_', ' ').trim();
      if (value.isNotEmpty && tag == null) {
        tag = value;
      } else if (value.isNotEmpty) {
        text.add(value);
      }
    } else if (lower.startsWith('artist:') ||
        lower.startsWith('parody:') ||
        lower.startsWith('copyright:')) {
      text.add(
        term.substring(term.indexOf(':') + 1).replaceAll('_', ' ').trim(),
      );
    } else if (!term.startsWith('-')) {
      text.add(term.replaceAll('_', ' '));
    }
  }
  final String q = text.where((t) => t.isNotEmpty).join(' ').trim();
  return {
    'sort': sort,
    'n': 48,
    'o': (page < 1 ? 0 : page - 1) * 48,
    'q': ?(q.isEmpty ? null : q),
    'tag': ?tag,
  };
}

Options _options(String? cookie) => Options(
  headers: {
    'X-Hea': '1',
    'Referer': '$hanimuBaseUrl/',
    'Accept': 'application/json',
    if (cookie != null) 'Cookie': cookie,
  },
  // Guest reads carry no cookie: the marker makes
  // the Dio interceptor strip any saved Cookie/
  // Authorization riding in the base headers for
  // this leg only (nhentai §1086 pattern). The
  // session cookie itself only ever travels to
  // hanimu.tv/www (dio.dart scope interceptor).
  extra: cookie == null ? {danbooruGuestRetryExtra: true} : null,
);

Future<Object?> _getJson(
  Dio dio,
  String path, {
  Map<String, dynamic>? query,
  CancelToken? cancelToken,
  String? cookie,
  Duration? timeout,
}) async {
  try {
    final Future<Response<dynamic>> request = dio.get<dynamic>(
      '$hanimuBaseUrl$path',
      queryParameters: query,
      cancelToken: cancelToken,
      options: _options(cookie),
    );
    final Response<dynamic> response = timeout == null
        ? await request
        : await request.timeout(timeout);
    return response.data;
  } on DioException catch (e) {
    final int? status = e.response?.statusCode;
    _logger.info('Hanimu leg face=manga outcome=error status=$status');
    if (status == 403 || status == 503) {
      throw const HanimuException(
        'Hanimu respondió con comprobación de acceso. '
        'Reconecta la sesión web en Editar cuenta y '
        'confirma con la palomita, luego reintenta.',
      );
    }
    rethrow;
  }
}

/// Enrich tagless cards from their detail before
/// painting (pool of eight, cached by hash, bounded
/// timeout): prohibited works drop, a failed detail
/// leaves the card unknown (detail still blocks on
/// open).
Future<({List<Post> posts, int enriched, int blocked, int unknown})>
_enrichCards(
  Dio dio,
  List<Post> cards, {
  CancelToken? cancelToken,
  String? cookie,
}) async {
  final List<Post?> result = List<Post?>.of(cards);
  int enriched = 0;
  int blocked = 0;
  int unknown = 0;
  final List<int> queue = [];
  for (int i = 0; i < cards.length; i++) {
    final String? hash = hanimuHashForId(cards[i].id);
    if (hash == null) {
      unknown++;
    } else if (_prohibitedHashes.contains(hash)) {
      result[i] = null;
      blocked++;
    } else if (_detailMetaByHash[hash] case final Post meta) {
      result[i] = meta;
      enriched++;
    } else {
      queue.add(i);
    }
  }
  int cursor = 0;
  Future<void> worker() async {
    while (cursor < queue.length) {
      final int i = queue[cursor++];
      final String hash = hanimuHashForId(cards[i].id)!;
      try {
        final Object? data = await _getJson(
          dio,
          '/api/manga/$hash',
          cancelToken: cancelToken,
          cookie: cookie,
          timeout: const Duration(seconds: 10),
        );
        final detail = parseHanimuMangaDetail(data);
        if (_prohibited(detail.post)) {
          _prohibitedHashes.add(hash);
          _knownDetails.remove(hash);
          _detailMetaByHash.remove(hash);
          result[i] = null;
          blocked++;
        } else {
          result[i] = detail.post;
          enriched++;
        }
      } on Object {
        unknown++;
      }
    }
  }

  final int workers = queue.length < 8 ? queue.length : 8;
  await Future.wait([for (int w = 0; w < workers; w++) worker()]);
  return (
    posts: [for (final Post? p in result) ?p],
    enriched: enriched,
    blocked: blocked,
    unknown: unknown,
  );
}

Future<List<Post>> hanimuSearch(
  Dio dio, {
  String tags = '',
  int page = 1,
  CancelToken? cancelToken,
  String? cookie,
}) async {
  final Map<String, dynamic>? query = hanimuSearchQuery(tags, page);
  if (query == null) {
    _logger.info(
      'Hanimu leg face=manga outcome=prohibited-query '
      'page=$page posts=0 blocked=0 unknown=0',
    );
    return const [];
  }
  final Object? data = await _getJson(
    dio,
    '/api/manga',
    query: query,
    cancelToken: cancelToken,
    cookie: cookie,
  );
  final List<Post> cards = parseHanimuMangaList(data);
  final enriched = await _enrichCards(
    dio,
    cards,
    cancelToken: cancelToken,
    cookie: cookie,
  );
  _logger.info(
    'Hanimu leg face=manga '
    'outcome=${enriched.posts.isEmpty ? 'empty' : 'ok'} '
    'page=$page posts=${enriched.posts.length} '
    'enriched=${enriched.enriched} '
    'blocked=${enriched.blocked} unknown=${enriched.unknown}',
  );
  return enriched.posts;
}

Future<({Post post, List<Post> pages})> hanimuDetail(
  Dio dio,
  String hash, {
  CancelToken? cancelToken,
  String? cookie,
  bool preferCache = false,
}) async {
  if (_prohibitedHashes.contains(hash)) {
    _logger.info(
      'Hanimu leg face=manga outcome=blocked-detail '
      'blocked=1 unknown=0',
    );
    throw UnsupportedError(prohibitedContentMessage);
  }
  final ({Post post, List<Post> pages})? cached = _knownDetails[hash];
  if (preferCache && cached != null) {
    _logger.info(
      'Hanimu leg face=manga outcome=pool-cache '
      'pages=${cached.pages.length} blocked=0 unknown=0',
    );
    return cached;
  }
  final Object? data = await _getJson(
    dio,
    '/api/manga/$hash',
    cancelToken: cancelToken,
    cookie: cookie,
  );
  final detail = parseHanimuMangaDetail(data);
  if (_prohibited(detail.post)) {
    _prohibitedHashes.add(hash);
    _knownDetails.remove(hash);
    _detailMetaByHash.remove(hash);
    _logger.info(
      'Hanimu leg face=manga outcome=blocked-detail '
      'blocked=1 unknown=0',
    );
    throw UnsupportedError(prohibitedContentMessage);
  }
  _logger.info(
    'Hanimu leg face=manga outcome=detail '
    'pages=${detail.pages.length} '
    'tags=${detail.post.allTags.length} blocked=0 unknown=0',
  );
  return detail;
}

/// Random work: one draw at a random offset over
/// the catalogue total; prohibited/empty draws
/// redraw, bounded.
Future<Post> hanimuRandom(
  Dio dio, {
  CancelToken? cancelToken,
  String? cookie,
  Random? random,
}) async {
  final Random rng = random ?? Random();
  final Object? first = await _getJson(
    dio,
    '/api/manga',
    query: {'sort': 'new', 'n': 1, 'o': 0},
    cancelToken: cancelToken,
    cookie: cookie,
  );
  final int total = first is Map ? (_int(first['total']) ?? 0) : 0;
  if (total <= 0) {
    throw const HanimuException(
      'Hanimu no respondió un manga al azar. Reintenta.',
    );
  }
  for (int attempt = 0; attempt < 5; attempt++) {
    final Object? data = await _getJson(
      dio,
      '/api/manga',
      query: {'sort': 'new', 'n': 1, 'o': rng.nextInt(total)},
      cancelToken: cancelToken,
      cookie: cookie,
    );
    final List<Post> cards = parseHanimuMangaList(data);
    if (cards.isEmpty) continue;
    final enriched = await _enrichCards(
      dio,
      cards,
      cancelToken: cancelToken,
      cookie: cookie,
    );
    if (enriched.posts.isEmpty) continue;
    final Post post = enriched.posts.first;
    if (isHanimuPartialPost(post)) {
      // Unknown card (detail failed): resolve the
      // detail so the block and pages are real.
      final String? hash = hanimuHashForId(post.id);
      if (hash == null) continue;
      try {
        return (await hanimuDetail(
          dio,
          hash,
          cancelToken: cancelToken,
          cookie: cookie,
        )).post;
      } on Object catch (e) {
        if (e is UnsupportedError) continue;
        rethrow;
      }
    }
    _logger.info(
      'Hanimu leg face=manga outcome=random '
      'blocked=${enriched.blocked} unknown=${enriched.unknown}',
    );
    return post;
  }
  throw const HanimuException(
    'Hanimu no respondió un manga al azar. Reintenta.',
  );
}

/// Detail tag tap searches the real route:
/// general tags via `tag=`, artist/parody via the
/// text search `q=` (no artist/parody parameter is
/// proven by HAR, so none is invented).
String hanimuTagSearchTag(String category, String tag) => switch (category) {
  'artist' => 'artist:$tag',
  'copyright' => 'parody:$tag',
  _ => 'tag:$tag',
};

List<({String name, String query})>? _categoriesCache;

/// Tag suggestions while typing, from the site's
/// own `/api/manga/tags` index (cached for the
/// run); prohibited names never suggest.
Future<List<String>> hanimuTagSuggestions(
  Dio dio,
  String typed, {
  String? cookie,
}) async {
  final String lower = typed.trim().toLowerCase();
  if (lower.length < 2) return const [];
  _categoriesCache ??= await hanimuCategories(dio, cookie: cookie);
  return [
    for (final category in _categoriesCache!)
      if (category.name.toLowerCase().contains(lower)) category.query,
  ].take(12).toList();
}

Future<List<({String name, String query})>> hanimuCategories(
  Dio dio, {
  CancelToken? cancelToken,
  String? cookie,
}) async {
  final Object? data = await _getJson(
    dio,
    '/api/manga/tags',
    cancelToken: cancelToken,
    cookie: cookie,
  );
  final categories = parseHanimuCategories(data);
  _logger.info(
    'Hanimu leg face=manga outcome=categories '
    'posts=${categories.length} blocked=0 unknown=0',
  );
  return categories;
}
