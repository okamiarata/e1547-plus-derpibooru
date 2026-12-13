/// Inkbunny Gallery support (§209 guest, §256 sign-in).
///
/// Official JSON API, read-only. Guest logs in as `guest`
/// and widens only that throwaway session's rating mask.
/// Sign-in (§256) is optional: username + the user's own
/// API key (enabled in Inkbunny account settings, used in
/// the password field of `api_login.php` — never the
/// account password, which the app never asks for). A
/// signed-in session's rating mask is never widened: the
/// account's own settings decide, plus the local NSFW
/// switch and hard prohibited-content rule. No cookies;
/// the `sid` lives only in memory (media `private_files`
/// URLs resolve with it at load time, never persisted).
library;

import 'package:dio/dio.dart';
import 'package:e1547/shared/data/media_headers.dart';

const String inkbunnyBaseUrl = 'https://inkbunny.net';

/// Identity-headers key holding the user's own Inkbunny
/// API key. Never sent as a literal header: only
/// `api_login.php` on inkbunny.net receives it.
const String inkbunnyApiKeyHeader = 'x-fluffyhoof-inkbunny-api-key';

const String inkbunnyUnavailableHelp =
    'Inkbunny did not answer. Check your connection and try again.';

class InkbunnyException implements Exception {
  const InkbunnyException(this.message, {this.statusCode, this.errorCode});

  final String message;
  final int? statusCode;
  final int? errorCode;

  @override
  String toString() => message;
}

bool isInkbunnyHost(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first;
  }
  if (name.startsWith('www.')) name = name.substring(4);
  return name == 'inkbunny.net';
}

String inkbunnyPostUrl(int id) => '$inkbunnyBaseUrl/s/$id';

String inkbunnyUserUrl(String username) =>
    '$inkbunnyBaseUrl/${Uri.encodeComponent(username)}';

String inkbunnyPoolUrl(int id) =>
    '$inkbunnyBaseUrl/poolview_process.php?pool_id=$id';

/// Synthetic child id for file/page [page] (>0) of submission
/// [submissionId]. Submission ids are far below 10^11, so
/// `id * 1000 + page` cannot collide with a real submission id
/// for any plausible page count (<1000), mirroring Pixiv.
int inkbunnyPagePostId(int submissionId, int page) =>
    page <= 0 ? submissionId : submissionId * 1000 + page;

({int submissionId, int page})? inkbunnyDecodePagePostId(int postId) {
  if (postId <= 100000000000) return null;
  final int page = postId % 1000;
  if (page <= 0) return null;
  return (submissionId: postId ~/ 1000, page: page);
}

class InkbunnyLink {
  const InkbunnyLink({
    required this.kind,
    this.postId,
    this.username,
    this.poolId,
    this.searchText,
    this.favsUserId,
  });

  /// `post`, `user`, `pool`, `search` or `favorites`.
  final String kind;
  final int? postId;
  final String? username;
  final int? poolId;
  final String? searchText;
  final int? favsUserId;

  String get url => switch (kind) {
    'user' => inkbunnyUserUrl(username!),
    'pool' => inkbunnyPoolUrl(poolId!),
    _ => inkbunnyPostUrl(postId ?? 0),
  };
}

const Set<String> _inkbunnyReservedSegments = {
  's',
  'gallery',
  'scraps',
  'account.php',
  'login.php',
  'poolview_process.php',
  'submissionsviewall.php',
  'userfavorites_process.php',
  'watchlist_process.php',
  'usersviewall.php',
};

bool _isInkbunnyUsername(String value) =>
    RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(value) &&
    !_inkbunnyReservedSegments.contains(value.toLowerCase());

/// Parses Inkbunny submission (`/s/<id>`), user (`/<name>`,
/// `/gallery/<name>`, `/scraps/<name>`), pool and search links.
InkbunnyLink? parseInkbunnyLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  if (!isInkbunnyHost(uri.host)) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .map(Uri.decodeComponent)
      .toList();
  if (segments.isEmpty) return null;
  final String first = segments.first.toLowerCase();
  if (first == 's' && segments.length >= 2) {
    final int? id = int.tryParse(segments[1]);
    if (id == null || id <= 0) return null;
    return InkbunnyLink(kind: 'post', postId: id);
  }
  if ((first == 'gallery' || first == 'scraps') && segments.length >= 2) {
    final String username = segments[1];
    if (!_isInkbunnyUsername(username)) return null;
    return InkbunnyLink(kind: 'user', username: username);
  }
  if (first == 'poolview_process.php') {
    final int? id = int.tryParse(uri.queryParameters['pool_id'] ?? '');
    if (id == null || id <= 0) return null;
    return InkbunnyLink(kind: 'pool', poolId: id);
  }
  if (first == 'userfavorites_process.php') {
    final int? id = int.tryParse(uri.queryParameters['favs_user_id'] ?? '');
    if (id == null || id <= 0) return null;
    return InkbunnyLink(kind: 'favorites', favsUserId: id);
  }
  if (first == 'submissionsviewall.php') {
    final String mode = (uri.queryParameters['mode'] ?? '').toLowerCase();
    if (mode == 'pool') {
      final int? id = int.tryParse(uri.queryParameters['pool_id'] ?? '');
      if (id == null || id <= 0) return null;
      return InkbunnyLink(kind: 'pool', poolId: id);
    }
    if (mode == 'userfavs') {
      final int? id = int.tryParse(uri.queryParameters['favs_user_id'] ?? '');
      if (id == null || id <= 0) return null;
      return InkbunnyLink(kind: 'favorites', favsUserId: id);
    }
    if (mode == 'search') {
      return InkbunnyLink(
        kind: 'search',
        searchText: uri.queryParameters['text'] ?? '',
      );
    }
    return null;
  }
  if (segments.length == 1 && _isInkbunnyUsername(segments.first)) {
    return InkbunnyLink(kind: 'user', username: segments.first);
  }
  return null;
}

enum InkbunnyQueryKind { list, user, post, pool, favorites, children }

class InkbunnySearchQuery {
  const InkbunnySearchQuery({
    required this.kind,
    this.text = '',
    this.username,
    this.postId,
    this.poolId,
    this.favsUserId,
    this.rating,
    this.orderBy = 'create_datetime',
    this.types = const [],
    this.contentTypes = const [],
    this.excludedTags = const [],
    this.scraps = 'both',
  });

  final InkbunnyQueryKind kind;

  /// Keyword text sent to `api_search.php` (`keywords=yes`).
  final String text;
  final String? username;
  final int? postId;
  final int? poolId;
  final int? favsUserId;

  /// `s`, `q` or `e`, filtered locally from the detail rating.
  final String? rating;
  final String orderBy;

  /// Inkbunny submission type ids for the Gallery content chip.
  final List<int> types;
  final List<String> contentTypes;

  /// `-tag` exclusions, filtered locally from detail keywords
  /// (never written to any account blacklist).
  final List<String> excludedTags;
  final String scraps;
}

/// Gallery content chip -> Inkbunny submission types:
/// 1 picture, 2 sketch, 3 series, 4 comic, 5 portfolio,
/// 6/7 Flash, 8/9 video, 10/11 music, 12 writing,
/// 13 character sheet, 14 photography.
List<int> inkbunnyTypesForContentType(String type) => switch (type) {
  'image' => const [1, 2, 3, 4, 5, 13, 14],
  'video' => const [8, 9],
  'music' => const [10, 11],
  'reading' => const [12],
  'web' => const [6, 7],
  _ => const [],
};

/// Translates the Gallery tag box to Inkbunny API search.
///
/// - empty: newest submissions
/// - plain words: keyword search (all words must match)
/// - `user:`/`uploader:`/`artist:`: that user's submissions
/// - `id:`: one submission; `parent:`: its extra files/pages
/// - `pool:<id>`: pool submissions in pool order
/// - `fav:<numeric user id>`: that user's favorites (a username
///   cannot be resolved to an id by the guest API, so it errors
///   honestly instead of guessing)
/// - `rating:s|q|e`, `-tag`: filtered locally
/// - `type:image|video|music|reading|web`: submission types
/// - `order:date|views|favs|score`: API orderby
/// - `scraps:only|no|both`
InkbunnySearchQuery inkbunnySearchQuery(String tags) {
  String? username;
  int? postId;
  int? poolId;
  int? favsUserId;
  String? rating;
  String orderBy = 'create_datetime';
  String scraps = 'both';
  bool children = false;
  final List<int> types = [];
  final List<String> contentTypes = [];
  final List<String> words = [];
  final List<String> excluded = [];

  for (final String raw in tags.trim().split(RegExp(r'\s+'))) {
    if (raw.isEmpty) continue;
    String token = raw.trim();
    if (token.startsWith('~')) token = token.substring(1);
    if (token.isEmpty) continue;
    final String lower = token.toLowerCase();
    if (lower.startsWith('-') && token.length > 1 && !lower.contains(':')) {
      excluded.add(token.substring(1).replaceAll('_', ' ').toLowerCase());
    } else if (lower.startsWith('user:') ||
        lower.startsWith('uploader:') ||
        lower.startsWith('artist:')) {
      final String name = token
          .substring(token.indexOf(':') + 1)
          .replaceFirst('@', '')
          .trim();
      if (_isInkbunnyUsername(name)) username = name;
    } else if (lower.startsWith('id:')) {
      postId = int.tryParse(token.substring(3));
    } else if (lower.startsWith('parent:')) {
      postId = int.tryParse(token.substring(7));
      children = postId != null;
    } else if (lower.startsWith('pool:')) {
      poolId = int.tryParse(token.substring(5));
      if (poolId != null) orderBy = 'pool_order';
    } else if (lower.startsWith('fav:')) {
      final String value = token.substring(4).trim();
      favsUserId = int.tryParse(value);
      if (favsUserId == null) {
        throw const InkbunnyException(
          'Inkbunny favorites by username cannot be resolved '
          'with the guest API. Use fav:<numeric user id> or '
          'open the favorites link from Inkbunny instead.',
        );
      }
      orderBy = 'fav_datetime';
    } else if (lower == 'rating:s' || lower == '-rating:e') {
      rating = 's';
    } else if (lower == 'rating:q') {
      rating = 'q';
    } else if (lower == 'rating:e') {
      rating = 'e';
    } else if (lower.startsWith('type:')) {
      final String contentType = lower.substring(5);
      types.addAll(inkbunnyTypesForContentType(contentType));
      if (inkbunnyTypesForContentType(contentType).isNotEmpty) {
        contentTypes.add(contentType);
      }
    } else if (lower.startsWith('order:')) {
      orderBy = switch (lower.substring(6)) {
        'views' => 'views',
        'favs' || 'score' || 'fav' => 'favs',
        'username' => 'username',
        _ => 'create_datetime',
      };
    } else if (lower.startsWith('scraps:')) {
      final String value = lower.substring(7);
      if (value == 'only' || value == 'no' || value == 'both') {
        scraps = value;
      }
    } else if (lower.contains(':')) {
      // Unknown metatag: dropped rather than sent as a keyword
      // that would silently empty the search.
      continue;
    } else {
      words.add(token.replaceAll('_', ' '));
    }
  }

  final InkbunnyQueryKind kind = children
      ? InkbunnyQueryKind.children
      : postId != null
      ? InkbunnyQueryKind.post
      : poolId != null
      ? InkbunnyQueryKind.pool
      : favsUserId != null
      ? InkbunnyQueryKind.favorites
      : username != null
      ? InkbunnyQueryKind.user
      : InkbunnyQueryKind.list;
  return InkbunnySearchQuery(
    kind: kind,
    text: words.join(' '),
    username: username,
    postId: postId,
    poolId: poolId,
    favsUserId: favsUserId,
    rating: rating,
    orderBy: orderBy,
    types: types,
    contentTypes: contentTypes,
    excludedTags: excluded,
    scraps: scraps,
  );
}

/// One API session: guest by default, or the user's own
/// username + API key (§256). The `sid` lives only in
/// memory; an expired sid (error 2) re-logs in once.
class InkbunnySession {
  InkbunnySession(this.dio, {this.username, this.apiKey});

  final Dio dio;
  final String? username;
  final String? apiKey;

  bool get signedIn =>
      (username ?? '').trim().isNotEmpty && (apiKey ?? '').trim().isNotEmpty;
  String? _sid;
  Future<String>? _loginInFlight;

  Future<String> _login({CancelToken? cancelToken}) {
    final String? sid = _sid;
    if (sid != null) return Future.value(sid);
    return _loginInFlight ??= _doLogin(
      cancelToken: cancelToken,
    ).whenComplete(() => _loginInFlight = null);
  }

  Future<String> _doLogin({CancelToken? cancelToken}) async {
    final Map<String, dynamic> data;
    try {
      data = await _request(
        'api_login.php',
        data: {
          'username': signedIn ? username!.trim() : 'guest',
          'password': signedIn ? apiKey!.trim() : '',
          'output_mode': 'json',
        },
        post: true,
        cancelToken: cancelToken,
      );
    } on InkbunnyException catch (e) {
      if (signedIn && e.errorCode == 0) {
        throw const InkbunnyException(
          'Inkbunny refused that sign-in: check the username '
          'and API key, and enable API Access in your '
          'Inkbunny account settings first. Never enter your '
          'account password here.',
          errorCode: 0,
        );
      }
      rethrow;
    }
    final Object? sid = data['sid'];
    if (sid is! String || sid.isEmpty) {
      throw const InkbunnyException(
        'Inkbunny guest login did not return a session. '
        'Try again later.',
      );
    }
    _sid = sid;
    registerInkbunnyMediaSid(sid);
    if (signedIn) return sid;
    // Widen only this throwaway guest session so NSFW-on can
    // see what the site allows guests to see; the app filters
    // locally for NSFW-off. Session-only: no account exists
    // here and nothing is saved to one.
    try {
      await _request(
        'api_userrating.php',
        query: const {
          'tag[2]': 'yes',
          'tag[3]': 'yes',
          'tag[4]': 'yes',
          'tag[5]': 'yes',
          'output_mode': 'json',
        },
        sid: sid,
        cancelToken: cancelToken,
      );
    } on InkbunnyException {
      // A guest session that keeps its default mask still
      // serves general submissions; do not fail the source.
    }
    return sid;
  }

  Future<Map<String, dynamic>> call(
    String endpoint, {
    Map<String, dynamic> query = const {},
    CancelToken? cancelToken,
  }) async {
    String sid = await _login(cancelToken: cancelToken);
    try {
      return await _request(
        endpoint,
        query: query,
        sid: sid,
        cancelToken: cancelToken,
      );
    } on InkbunnyException catch (e) {
      if (e.errorCode != 2) rethrow;
      // Expired guest sid: one fresh guest login, one retry.
      _sid = null;
      sid = await _login(cancelToken: cancelToken);
      return _request(
        endpoint,
        query: query,
        sid: sid,
        cancelToken: cancelToken,
      );
    }
  }

  Future<Map<String, dynamic>> _request(
    String endpoint, {
    Map<String, dynamic> query = const {},
    Map<String, dynamic>? data,
    String? sid,
    bool post = false,
    CancelToken? cancelToken,
  }) async {
    final Response<dynamic> response;
    try {
      response = post
          ? await dio.post<dynamic>(
              '$inkbunnyBaseUrl/$endpoint',
              data: data,
              options: Options(
                contentType: Headers.formUrlEncodedContentType,
                responseType: ResponseType.json,
                validateStatus: (status) => status != null && status < 500,
              ),
              cancelToken: cancelToken,
            )
          : await dio.get<dynamic>(
              '$inkbunnyBaseUrl/$endpoint',
              queryParameters: {...query, if (sid != null) 'sid': sid},
              options: Options(
                responseType: ResponseType.json,
                validateStatus: (status) => status != null && status < 500,
              ),
              cancelToken: cancelToken,
            );
    } on DioException catch (e) {
      final int? status = e.response?.statusCode;
      throw InkbunnyException(
        status == null
            ? 'Could not reach Inkbunny: ${e.message ?? e.type.name}. '
                  '$inkbunnyUnavailableHelp'
            : 'Inkbunny answered HTTP $status. Try again later.',
        statusCode: status,
      );
    }
    final int status = response.statusCode ?? 200;
    final Object? body = response.data;
    if (body is! Map) {
      throw InkbunnyException(
        status >= 400
            ? 'Inkbunny answered HTTP $status. Try again later.'
            : 'Inkbunny answered with data the app could not read. '
                  'Try again later.',
        statusCode: status,
      );
    }
    final Map<String, dynamic> map = body.map(
      (key, value) => MapEntry(key.toString(), value),
    );
    final Object? errorCode = map['error_code'];
    if (errorCode != null) {
      final int? code = errorCode is num
          ? errorCode.round()
          : int.tryParse(errorCode.toString());
      final String message = map['error_message']?.toString().trim() ?? '';
      throw InkbunnyException(
        message.isEmpty
            ? 'Inkbunny API error ${code ?? errorCode}. Try again later.'
            : 'Inkbunny: $message',
        statusCode: status,
        errorCode: code,
      );
    }
    if (status >= 400) {
      throw InkbunnyException(
        'Inkbunny answered HTTP $status. Try again later.',
        statusCode: status,
      );
    }
    return map;
  }
}

/// Guest alias kept for existing call sites.
typedef InkbunnyGuestSession = InkbunnySession;
