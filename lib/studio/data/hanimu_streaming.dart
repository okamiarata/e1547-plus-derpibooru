import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart' show Logger;
import 'package:e1547/post/data/post.dart' show Rating;
import 'package:e1547/post/data/prohibited_content.dart';
import 'package:e1547/shared/data/media_headers.dart'
    show browserUserAgentForPlatform;

/// §1097 Hanimu (hanimu.tv — not Hanime) Streaming
/// face. The catalogue API is public and keyless;
/// account routes ride the optional website session
/// (same-origin cookie plus `X-Hea: 1`). Site rule:
/// streams only through the official player, nothing
/// drawn over the picture, no download — the playable
/// URL handed to the stage is always the official
/// embed (`/embed/<slug>?controls=0`); `video.hls`
/// and every manifest are never read or extracted.
/// NSFW always. Guest has no heart (Bookmarks); the
/// heart exists only signed in, writing the account
/// vote and painting liked only after the site
/// confirms (204).
const String hanimuOrigin = 'https://hanimu.tv';

/// Developers ask API clients to identify honestly.
const String hanimuUserAgent = 'FluffyHoofs (+https://okamiarata.xyz)';

void _hanimuLog(String section, String outcome) {
  Logger('Hanimu').info(
    'Hanimu leg face=video section={section} outcome={outcome}',
    {'section': section, 'outcome': outcome},
  );
}

/// Hard block, no unlock, every surface (list, detail,
/// search, categories): the shared prohibitedSignals
/// for the hanimu.tv host (registered in
/// prohibited_content by the Manga-face round) plus a
/// direct minor-signal check on the complete tags the
/// catalogue carries, so the block holds even before
/// that registration lands. Filtered before painting.
bool hanimuContentBlocked({
  required Iterable<String> tags,
  String title = '',
  String description = '',
}) {
  final List<String> tagList = tags.toList();
  if (prohibitedSignals(
    host: 'hanimu.tv',
    tags: [title, ...tagList],
    description: description,
    rating: Rating.e,
  )) {
    return true;
  }
  if (title.isNotEmpty && hasMinorSignal(title)) return true;
  if (tagList.any(hasMinorSignal)) return true;
  return description.isNotEmpty &&
      hasMinorSignal(description, prose: true);
}

/// A search term that is itself prohibited answers
/// empty and never navigates anywhere.
bool hanimuSearchTermBlocked(String term) =>
    term.trim().isNotEmpty &&
    hanimuContentBlocked(tags: [term.trim()], title: term.trim());

String _text(Object? value) => value == null ? '' : '$value'.trim();

List<String> _stringList(Object? value) => [
  if (value is List)
    for (final Object? item in value)
      if (_text(item).isNotEmpty) _text(item),
];

Object? _decode(Object? data) {
  if (data is! String) return data;
  try {
    return jsonDecode(data);
  } on Object {
    return null;
  }
}

/// One catalogue video (an episode). Only the fields
/// the entry/detail paint; the stream block of the
/// payload is deliberately never parsed.
class HanimuVideo {
  const HanimuVideo({
    required this.slug,
    required this.title,
    this.seriesSlug = '',
    this.seriesName = '',
    this.episode = '',
    this.studioSlug = '',
    this.studioName = '',
    this.description = '',
    this.tags = const [],
    this.thumbnailUrl = '',
    this.coverUrl = '',
  });

  final String slug;
  final String title;
  final String seriesSlug;
  final String seriesName;
  final String episode;
  final String studioSlug;
  final String studioName;
  final String description;
  final List<String> tags;
  final String thumbnailUrl;
  final String coverUrl;

  /// The one playable URL: the official embed with
  /// the site's own controls off (the stage bridge is
  /// another round's; nothing is drawn over it here).
  String get embedUrl =>
      '$hanimuOrigin/embed/${Uri.encodeComponent(slug)}?controls=0';

  bool get blocked => hanimuContentBlocked(
    tags: tags,
    title: title,
    description: description,
  );
}

HanimuVideo? parseHanimuVideo(Object? data) {
  Object? node = _decode(data);
  if (node is Map) {
    final Map<dynamic, dynamic> map = node;
    // Detail answers may wrap the video once.
    for (final String key in const ['item', 'video', 'data']) {
      final Object? wrapped = map[key];
      if (wrapped is Map && _text(wrapped['slug']).isNotEmpty) {
        node = wrapped;
        break;
      }
    }
  }
  if (node is! Map) return null;
  final String slug = _text(node['slug']);
  if (slug.isEmpty) return null;
  final Map<dynamic, dynamic> series = node['series'] is Map
      ? node['series'] as Map
      : const {};
  final Map<dynamic, dynamic> studio = node['studio'] is Map
      ? node['studio'] as Map
      : const {};
  final Map<dynamic, dynamic> images = node['images'] is Map
      ? node['images'] as Map
      : const {};
  String image(String key) {
    final String url = _text(images[key]);
    return url.startsWith('http') ? url : '';
  }

  final List<String> titles = _stringList(node['titles']);
  final HanimuVideo video = HanimuVideo(
    slug: slug,
    title: _text(node['title']).isNotEmpty
        ? _text(node['title'])
        : titles.isNotEmpty
        ? titles.first
        : slug.replaceAll('-', ' '),
    seriesSlug: _text(series['slug']),
    seriesName: _text(series['name']),
    episode: _text(series['episode']),
    studioSlug: _text(studio['slug']),
    studioName: _text(studio['name']),
    description: _text(node['description']),
    tags: _stringList(node['tags']),
    thumbnailUrl: image('thumb').isNotEmpty
        ? image('thumb')
        : image('still'),
    coverUrl: image('cover').isNotEmpty ? image('cover') : image('still'),
  );
  return video.blocked ? null : video;
}

class HanimuCataloguePage {
  const HanimuCataloguePage({
    required this.total,
    required this.items,
    this.next,
  });

  final int total;
  final List<HanimuVideo> items;
  final Object? next;
}

/// `GET /api/v1/videos` page; blocked items are
/// filtered here, before anything paints.
HanimuCataloguePage parseHanimuCataloguePage(Object? data) {
  final Object? node = _decode(data);
  if (node is! Map) {
    return const HanimuCataloguePage(total: 0, items: []);
  }
  final Object? rows = node['items'] ?? node['data'] ?? node['videos'];
  final List<HanimuVideo> items = [
    if (rows is List)
      for (final Object? row in rows)
        if (parseHanimuVideo(row) case final HanimuVideo video) video,
  ];
  final int total = node['total'] is num
      ? (node['total'] as num).toInt()
      : items.length;
  return HanimuCataloguePage(total: total, items: items, next: node['next']);
}

class HanimuSeries {
  const HanimuSeries({
    required this.slug,
    required this.name,
    this.studioName = '',
    this.description = '',
    this.tags = const [],
    this.coverUrl = '',
    this.episodes = const [],
  });

  final String slug;
  final String name;
  final String studioName;
  final String description;
  final List<String> tags;
  final String coverUrl;
  final List<HanimuVideo> episodes;

  bool get blocked =>
      hanimuContentBlocked(tags: tags, title: name, description: description);
}

/// `GET /api/v1/series/<slug>`: the series with its
/// episodes in site order. Tolerant of one wrapper
/// level; blocked episodes never leave the parser.
HanimuSeries? parseHanimuSeries(Object? data, {String slug = ''}) {
  Object? node = _decode(data);
  if (node is! Map) return null;
  Map<dynamic, dynamic> head = node;
  if (node['series'] is Map) head = node['series'] as Map;
  if (node['item'] is Map) head = node['item'] as Map;
  final Object? rows =
      node['items'] ?? node['episodes'] ?? node['videos'] ?? head['items'];
  final List<HanimuVideo> episodes = [
    if (rows is List)
      for (final Object? row in rows)
        if (parseHanimuVideo(row) case final HanimuVideo video) video,
  ];
  final Map<dynamic, dynamic> studio = head['studio'] is Map
      ? head['studio'] as Map
      : const {};
  final Map<dynamic, dynamic> images = head['images'] is Map
      ? head['images'] as Map
      : const {};
  final String seriesSlug = _text(head['slug']).isNotEmpty
      ? _text(head['slug'])
      : slug;
  if (seriesSlug.isEmpty && episodes.isEmpty) return null;
  final HanimuSeries series = HanimuSeries(
    slug: seriesSlug,
    name: _text(head['name']).isNotEmpty
        ? _text(head['name'])
        : episodes.isNotEmpty && episodes.first.seriesName.isNotEmpty
        ? episodes.first.seriesName
        : seriesSlug.replaceAll('-', ' '),
    studioName: _text(studio['name']),
    description: _text(head['description']),
    tags: _stringList(head['tags']),
    coverUrl: _text(images['cover']).startsWith('http')
        ? _text(images['cover'])
        : episodes.isNotEmpty
        ? episodes.first.coverUrl
        : '',
    episodes: episodes,
  );
  return series.blocked ? null : series;
}

/// `GET /api/v1/tags` rows with counts; prohibited
/// tags are never offered as categories.
List<({String name, int count})> parseHanimuTags(Object? data) {
  final Object? node = _decode(data);
  final Object? rows = node is Map
      ? (node['items'] ?? node['tags'] ?? node['data'])
      : node;
  final List<({String name, int count})> out = [];
  void add(String name, Object? count) {
    name = name.trim();
    if (name.isEmpty || hanimuSearchTermBlocked(name)) return;
    out.add((name: name, count: count is num ? count.toInt() : 0));
  }

  if (rows is List) {
    for (final Object? row in rows) {
      if (row is Map) {
        add(
          _text(row['name'] ?? row['tag'] ?? row['slug']),
          row['count'] ?? row['videos'] ?? row['total'],
        );
      } else {
        add(_text(row), null);
      }
    }
  } else if (rows is Map) {
    for (final MapEntry<dynamic, dynamic> e in rows.entries) {
      add(_text(e.key), e.value);
    }
  }
  out.sort((a, b) => b.count.compareTo(a.count));
  return out;
}

class HanimuStudio {
  const HanimuStudio({required this.slug, required this.name, this.count = 0});

  final String slug;
  final String name;
  final int count;
}

/// `GET /api/v1/studios` rows.
List<HanimuStudio> parseHanimuStudios(Object? data) {
  final Object? node = _decode(data);
  final Object? rows = node is Map
      ? (node['items'] ?? node['studios'] ?? node['data'])
      : node;
  return [
    if (rows is List)
      for (final Object? row in rows)
        if (row is Map && _text(row['slug'] ?? row['name']).isNotEmpty)
          HanimuStudio(
            slug: _text(row['slug']).isNotEmpty
                ? _text(row['slug'])
                : _text(row['name']),
            name: _text(row['name']).isNotEmpty
                ? _text(row['name'])
                : _text(row['slug']),
            count: (row['count'] ?? row['videos'] ?? row['series']) is num
                ? ((row['count'] ?? row['videos'] ?? row['series']) as num)
                      .toInt()
                : 0,
          ),
  ];
}

class HanimuPlaylist {
  const HanimuPlaylist({
    required this.id,
    required this.name,
    this.kind = 'custom',
    this.visibility = '',
    this.slugs = const [],
  });

  final String id;
  final String name;

  /// `later` (Watch Later) or `custom`.
  final String kind;
  final String visibility;
  final List<String> slugs;

  bool get isWatchLater => kind == 'later';
}

List<String> _slugRows(Object? rows) => [
  if (rows is List)
    for (final Object? row in rows)
      if (row is Map
          ? _text(row['slug']).isNotEmpty
          : _text(row).isNotEmpty)
        row is Map ? _text(row['slug']) : _text(row),
];

HanimuPlaylist? _parseHanimuPlaylist(Object? row) {
  if (row is! Map) return null;
  final String id = _text(row['id']);
  if (id.isEmpty) return null;
  return HanimuPlaylist(
    id: id,
    name: _text(row['name']),
    kind: _text(row['kind']).isEmpty ? 'custom' : _text(row['kind']),
    visibility: _text(row['visibility']),
    slugs: _slugRows(row['items'] ?? row['slugs'] ?? row['videos']),
  );
}

/// `GET /api/playlists/public` rows.
List<HanimuPlaylist> parseHanimuPublicPlaylists(Object? data) {
  final Object? node = _decode(data);
  final Object? rows = node is Map
      ? (node['items'] ?? node['playlists'] ?? node['data'])
      : node;
  return [
    if (rows is List)
      for (final Object? row in rows)
        if (_parseHanimuPlaylist(row) case final HanimuPlaylist playlist)
          playlist,
  ];
}

/// The account library of `GET /api/me`: history,
/// votes (liked = vote 1), playlists (Watch Later is
/// the `later` kind), follows (series slug bare,
/// `tag:<tag>`, `studio:<name>`) and saved.
class HanimuMeLibrary {
  const HanimuMeLibrary({
    required this.username,
    this.historySlugs = const [],
    this.likedSlugs = const [],
    this.playlists = const [],
    this.follows = const [],
    this.savedSlugs = const [],
  });

  final String username;
  final List<String> historySlugs;
  final List<String> likedSlugs;
  final List<HanimuPlaylist> playlists;
  final List<String> follows;
  final List<String> savedSlugs;

  HanimuPlaylist? get watchLater {
    for (final HanimuPlaylist playlist in playlists) {
      if (playlist.isWatchLater) return playlist;
    }
    return null;
  }
}

HanimuMeLibrary? parseHanimuMeLibrary(Object? data) {
  final Object? node = _decode(data);
  if (node is! Map) return null;
  final Object? user = node['user'];
  final String username = user is Map
      ? _text(user['username'] ?? user['name'] ?? user['displayName'])
      : _text(user);
  final Map<dynamic, dynamic> library = node['library'] is Map
      ? node['library'] as Map
      : node;
  if (username.isEmpty && node['library'] is! Map) return null;
  final List<String> liked = [
    if (library['votes'] is List)
      for (final Object? row in library['votes'] as List)
        if (row is Map &&
            (row['vote'] == 1 || row['vote'] == '1') &&
            _text(row['slug']).isNotEmpty)
          _text(row['slug']),
  ];
  final List<String> follows = [
    if (library['follows'] is List)
      for (final Object? row in library['follows'] as List)
        if (row is Map
            ? _text(row['series'] ?? row['target'] ?? row['slug']).isNotEmpty
            : _text(row).isNotEmpty)
          row is Map
              ? _text(row['series'] ?? row['target'] ?? row['slug'])
              : _text(row),
  ];
  return HanimuMeLibrary(
    username: username,
    historySlugs: _slugRows(library['history']),
    likedSlugs: liked,
    playlists: [
      if (library['playlists'] is List)
        for (final Object? row in library['playlists'] as List)
          if (_parseHanimuPlaylist(row) case final HanimuPlaylist playlist)
            playlist,
    ],
    follows: follows,
    savedSlugs: _slugRows(library['saved']),
  );
}

Dio _hanimuDio() => Dio(
  BaseOptions(
    connectTimeout: const Duration(seconds: 15),
    sendTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 25),
  ),
);

/// Catalogue requests never carry the session: the
/// public API is keyless and guest-clean.
Map<String, String> _catalogueHeaders() => const {
  'User-Agent': hanimuUserAgent,
  'Accept': 'application/json',
};

/// Account requests: cookie only ever to hanimu.tv,
/// plus the site's `X-Hea: 1` marker on `/api/*`
/// (never on the public `/api/v1/*` catalogue).
Map<String, String> _accountHeaders(String cookie) => {
  // §1161: account writes replay browser shape like
  // the /api/me proof, not the catalogue app agent.
  'User-Agent': browserUserAgentForPlatform,
  'Referer': hanimuOrigin,
  'Origin': hanimuOrigin,
  'Accept': 'application/json',
  'X-Hea': '1',
  if (cookie.trim().contains('=')) 'Cookie': cookie.trim(),
};

String _siteError(Object? data, String fallback) {
  final Object? node = _decode(data);
  final String error = node is Map ? _text(node['error']) : '';
  return error.isEmpty ? fallback : 'Hanimu: $error';
}

Future<Object?> _hanimuGet(
  String section,
  String url, {
  required Map<String, String> headers,
  Dio? dio,
}) async {
  try {
    final Response<Object?> r = await (dio ?? _hanimuDio()).get<Object?>(
      url,
      options: Options(headers: headers, validateStatus: (_) => true),
    );
    final int status = r.statusCode ?? 0;
    if (status >= 400) {
      _hanimuLog(section, 'http-$status');
      throw StateError(
        _siteError(
          r.data,
          'Hanimu answered $status for this section. '
          'Try again in a moment.',
        ),
      );
    }
    _hanimuLog(section, 'ok');
    return _decode(r.data);
  } on DioException {
    _hanimuLog(section, 'error');
    throw StateError(
      'Hanimu could not be reached. Check the connection '
      'and try again.',
    );
  }
}

/// `GET /api/v1/videos` with the site's own filters:
/// free text `q`, repeatable `tag` (AND), `series`,
/// `studio`, sort/order and limit/offset paging.
Future<HanimuCataloguePage> hanimuCatalogue({
  String query = '',
  List<String> tags = const [],
  String series = '',
  String studio = '',
  String sort = 'latest',
  int limit = 60,
  int offset = 0,
  String section = 'catalogue',
  Dio? dio,
}) async {
  final Uri uri = Uri(
    scheme: 'https',
    host: 'hanimu.tv',
    path: '/api/v1/videos',
    queryParameters: {
      if (query.trim().isNotEmpty) 'q': query.trim(),
      if (tags.isNotEmpty) 'tag': tags,
      if (series.trim().isNotEmpty) 'series': series.trim(),
      if (studio.trim().isNotEmpty) 'studio': studio.trim(),
      'sort': sort,
      'limit': '${limit.clamp(1, 100)}',
      if (offset > 0) 'offset': '$offset',
    },
  );
  final Object? data = await _hanimuGet(
    section,
    uri.toString(),
    headers: _catalogueHeaders(),
    dio: dio,
  );
  final HanimuCataloguePage page = parseHanimuCataloguePage(data);
  if (page.items.isEmpty) _hanimuLog(section, 'empty');
  return page;
}

/// `GET /api/v1/videos/<slug>` — resolves a liked /
/// history / playlist slug to its full entry. Null
/// when the video is gone or hard-blocked.
Future<HanimuVideo?> hanimuVideoBySlug(String slug, {Dio? dio}) async {
  try {
    final Object? data = await _hanimuGet(
      'video',
      '$hanimuOrigin/api/v1/videos/${Uri.encodeComponent(slug)}',
      headers: _catalogueHeaders(),
      dio: dio,
    );
    return parseHanimuVideo(data);
  } on StateError {
    return null;
  }
}

/// `GET /api/v1/series/<slug>` episodes in site order.
Future<List<HanimuVideo>> hanimuSeriesEpisodes(
  String slug, {
  Dio? dio,
}) async {
  final Object? data = await _hanimuGet(
    'series',
    '$hanimuOrigin/api/v1/series/${Uri.encodeComponent(slug)}',
    headers: _catalogueHeaders(),
    dio: dio,
  );
  return parseHanimuSeries(data, slug: slug)?.episodes ?? const [];
}

Future<List<({String name, int count})>> hanimuTags({Dio? dio}) async {
  final Object? data = await _hanimuGet(
    'categories',
    '$hanimuOrigin/api/v1/tags',
    headers: _catalogueHeaders(),
    dio: dio,
  );
  return parseHanimuTags(data);
}

Future<List<HanimuStudio>> hanimuStudios({Dio? dio}) async {
  final Object? data = await _hanimuGet(
    'categories',
    '$hanimuOrigin/api/v1/studios',
    headers: _catalogueHeaders(),
    dio: dio,
  );
  return parseHanimuStudios(data);
}

/// `GET /api/me` with the website session. Null when
/// there is no usable session (guest, expired, or the
/// site does not name a user) — never a false signed
/// state from cookies alone.
Future<HanimuMeLibrary?> hanimuMe(String cookie, {Dio? dio}) async {
  if (!cookie.trim().contains('=')) return null;
  try {
    final Response<Object?> r = await (dio ?? _hanimuDio()).get<Object?>(
      '$hanimuOrigin/api/me',
      options: Options(
        headers: _accountHeaders(cookie),
        validateStatus: (_) => true,
      ),
    );
    final int status = r.statusCode ?? 0;
    if (status >= 400) {
      _hanimuLog('account', 'http-$status');
      return null;
    }
    final HanimuMeLibrary? me = parseHanimuMeLibrary(r.data);
    _hanimuLog('account', me == null ? 'guest' : 'ok');
    return me;
  } on DioException {
    _hanimuLog('account', 'error');
    return null;
  }
}

Future<void> _hanimuWrite(
  String section,
  String method,
  String url, {
  required String cookie,
  Object? data,
  Dio? dio,
}) async {
  if (!cookie.trim().contains('=')) {
    _hanimuLog(section, 'no-session');
    throw StateError(
      'Hanimu needs your website session for this; '
      'sign in inside FluffyHoofs and try again.',
    );
  }
  try {
    final Response<Object?> r = await (dio ?? _hanimuDio()).request<Object?>(
      url,
      data: data,
      options: Options(
        method: method,
        headers: {
          ..._accountHeaders(cookie),
          if (data != null) 'Content-Type': 'application/json',
        },
        validateStatus: (_) => true,
      ),
    );
    final int status = r.statusCode ?? 0;
    // Account writes answer 204 with no body (playlist
    // item writes answer 200 with the playlist, create
    // 201): any 2xx is the site confirming; anything
    // else is a refusal and nothing paints as done.
    if (status < 200 || status >= 300) {
      _hanimuLog(section, 'refused-$status');
      throw StateError(
        _siteError(
          r.data,
          'Hanimu did not confirm the change; reconnect '
          'its website session and try again.',
        ),
      );
    }
    _hanimuLog(section, 'confirmed');
  } on DioException {
    _hanimuLog(section, 'error');
    throw StateError(
      'Hanimu could not be reached; the change was '
      'not confirmed.',
    );
  }
}

/// Heart on/off = the account vote (`PUT
/// /api/library/votes/<slug>` `{vote: 1|0}`), confirmed
/// by the site's 204 before the caller paints liked.
/// Guest never reaches here (Bookmarks instead).
Future<void> hanimuSetLike({
  required String cookie,
  required String slug,
  required bool liked,
  Dio? dio,
}) async {
  String outcome = 'error';
  try {
    await _hanimuWrite(
      'like',
      'PUT',
      '$hanimuOrigin/api/library/votes/${Uri.encodeComponent(slug)}',
      cookie: cookie,
      data: {'vote': liked ? 1 : 0},
      dio: dio,
    );
    outcome = 'confirmed';
  } on StateError {
    outcome = 'refused';
    Logger('HanimuLike').info(
      'HanimuLike leg outcome={outcome} liked={liked}',
      {'outcome': outcome, 'liked': liked},
    );
    rethrow;
  }
  Logger('HanimuLike').info('HanimuLike leg outcome={outcome} liked={liked}', {
    'outcome': outcome,
    'liked': liked,
  });
}

/// Follow/unfollow a series (bare slug), `tag:<tag>`
/// or `studio:<name>` on the account.
Future<void> hanimuSetFollow({
  required String cookie,
  required String target,
  required bool follow,
  Dio? dio,
}) {
  // The colon of tag:/studio: targets stays literal in
  // the path segment; everything else is encoded.
  final String segment = Uri.encodeComponent(
    target.trim(),
  ).replaceAll('%3A', ':');
  return _hanimuWrite(
    'follow',
    follow ? 'PUT' : 'DELETE',
    '$hanimuOrigin/api/library/follows/$segment',
    cookie: cookie,
    dio: dio,
  );
}

/// Watch Later is the account playlist of kind
/// `later`: add/remove one video by slug.
Future<void> hanimuSetWatchLater({
  required String cookie,
  required String playlistId,
  required String slug,
  required bool add,
  Dio? dio,
}) => _hanimuWrite(
  'watch-later',
  add ? 'PUT' : 'DELETE',
  '$hanimuOrigin/api/playlists/${Uri.encodeComponent(playlistId)}'
  '/items/${Uri.encodeComponent(slug)}',
  cookie: cookie,
  dio: dio,
);

/// Create a playlist on the account (`POST
/// /api/playlists`, 201). Throws unless the site
/// confirms; never a local list dressed as account.
Future<HanimuPlaylist?> hanimuCreatePlaylist({
  required String cookie,
  required String name,
  String description = '',
  String visibility = 'private',
  List<String> slugs = const [],
  Dio? dio,
}) async {
  if (!cookie.trim().contains('=')) {
    _hanimuLog('playlists', 'no-session');
    throw StateError(
      'Hanimu needs your website session to create a '
      'playlist on the account.',
    );
  }
  try {
    final Response<Object?> r = await (dio ?? _hanimuDio()).post<Object?>(
      '$hanimuOrigin/api/playlists',
      data: {
        'name': name.trim(),
        'description': description,
        'visibility': visibility,
        'slugs': slugs,
      },
      options: Options(
        headers: {
          ..._accountHeaders(cookie),
          'Content-Type': 'application/json',
        },
        validateStatus: (_) => true,
      ),
    );
    final int status = r.statusCode ?? 0;
    if (status < 200 || status >= 300) {
      _hanimuLog('playlists', 'refused-$status');
      throw StateError(
        _siteError(
          r.data,
          'Hanimu did not confirm the playlist; '
          'reconnect its website session and try again.',
        ),
      );
    }
    _hanimuLog('playlists', 'confirmed');
    final Object? node = _decode(r.data);
    return _parseHanimuPlaylist(
      node is Map ? (node['playlist'] ?? node['item'] ?? node) : node,
    );
  } on DioException {
    _hanimuLog('playlists', 'error');
    throw StateError(
      'Hanimu could not be reached; the playlist was '
      'not created.',
    );
  }
}

/// Public playlists (`GET /api/playlists/public`).
Future<List<HanimuPlaylist>> hanimuPublicPlaylists({
  String cookie = '',
  String sort = 'popular',
  int offset = 0,
  Dio? dio,
}) async {
  final Uri uri = Uri(
    scheme: 'https',
    host: 'hanimu.tv',
    path: '/api/playlists/public',
    queryParameters: {'sort': sort, if (offset > 0) 'offset': '$offset'},
  );
  final Object? data = await _hanimuGet(
    'playlists',
    uri.toString(),
    headers: _accountHeaders(cookie),
    dio: dio,
  );
  return parseHanimuPublicPlaylists(data);
}

/// Record playback position on the account history
/// (`PUT /api/library/history/<slug>`). Wired by the
/// stage round that owns position; defined here so
/// the route lives with the rest of the account API.
Future<void> hanimuRecordHistory({
  required String cookie,
  required String slug,
  required num position,
  Dio? dio,
}) => _hanimuWrite(
  'history',
  'PUT',
  '$hanimuOrigin/api/library/history/${Uri.encodeComponent(slug)}',
  cookie: cookie,
  data: {'position': position},
  dio: dio,
);
