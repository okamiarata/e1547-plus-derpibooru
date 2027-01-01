/// Inkbunny Gallery support (§209 guest, §256 sign-in).
///
/// Official JSON API, read-only. Guest logs in as `guest`
/// and widens only that throwaway session's rating mask.
/// Sign-in (§758, wiki.inkbunny.net/wiki/API) is optional:
/// there is NO API key and referral codes are invites, not
/// credentials. It is username + account password with
/// "Enable API Access" on in Account Settings; the password
/// is sent once to `api_login.php` and never stored — only
/// the returned `sid` (+ user id) is kept, and when it
/// expires (error 1/2, after days) the user signs in again.
/// A signed-in session's rating mask is never widened: the
/// account's own settings decide, plus the local NSFW
/// switch and hard prohibited-content rule.
///
/// §335 (HAR 2026-12-14): Follow/unfollow and fav/unfav are
/// website actions (`watchuser_process.php`,
/// `submissionfav_process.php`, page token), so they need
/// the captured website session like Weasyl/Itaku. Post
/// Updates ride the signed API search
/// (`unread_submissions=yes`); Follows reads the website
/// watch list. The website cookie only ever travels to
/// inkbunny.net/www (dio layer).
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/shared/data/media_headers.dart';

const String inkbunnyBaseUrl = 'https://inkbunny.net';

/// §758 identity-headers keys holding the API session id
/// (and numeric user id) returned by `api_login.php`.
/// Never sent as literal headers: the sid rides only as
/// the `sid` parameter on inkbunny.net API calls.
const String inkbunnySidHeader = 'x-fluffyhoof-inkbunny-sid';
const String inkbunnyUserIdHeader = 'x-fluffyhoof-inkbunny-user-id';

/// Legacy (§256/§343) invented "API key" storage. §758
/// removes it on save/guest; it is never read as a
/// credential again (at most migrated once as the
/// password it was actually sent as, then deleted).
const String inkbunnyApiKeyHeader = 'x-fluffyhoof-inkbunny-api-key';

/// Stored API sid for [headers], or null when guest.
String? inkbunnySidFromHeaders(Map<String, String>? headers) {
  final String? sid = headers?[inkbunnySidHeader]?.trim();
  return sid == null || sid.isEmpty ? null : sid;
}

/// Stored numeric user id for [headers], when known.
int? inkbunnyUserIdFromHeaders(Map<String, String>? headers) =>
    int.tryParse(headers?[inkbunnyUserIdHeader] ?? '');

/// Honest re-login notice (§758): sid expired and no
/// password is stored to mint a new one silently.
const String inkbunnySessionExpiredHelp =
    'Your Inkbunny API session expired. Sign in again in '
    'Edit account with your username and password, and '
    'make sure "Enable API Access" is on in your Inkbunny '
    'Account Settings.';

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
/// [submissionId]: `id * 1000 + page`, mirroring Pixiv.
///
/// §1019: the decode threshold was 10^11, but a real child id
/// is far smaller (submission 4010487 page 1 = 4010487001), so
/// children never decoded: the Children thumbnail fetched the
/// synthetic id as a real submission, failed with the warning
/// tile, and only painted after opening the child through
/// search seeded it. Real submission ids are in the millions;
/// a synthetic id of any submission past 100k exceeds 10^8,
/// so that is the threshold. Callers that fetch verify the
/// exact child exists and fall back to the id itself, so a
/// future real id past 10^8 still resolves.
int inkbunnyPagePostId(int submissionId, int page) =>
    page <= 0 ? submissionId : submissionId * 1000 + page;

({int submissionId, int page})? inkbunnyDecodePagePostId(int postId) {
  if (postId <= 100000000) return null;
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
  'journals',
  'j',
  'profile.php',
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
  if (first == 'journals' && segments.length >= 2) {
    final String username = segments[1];
    if (!_isInkbunnyUsername(username)) return null;
    return InkbunnyLink(kind: 'user', username: username);
  }
  if (first == 'j' && segments.length >= 2) {
    // /j/<id>-<username>-<slug>: journal of that artist.
    final List<String> parts = segments[1].split('-');
    if (parts.length >= 2 && _isInkbunnyUsername(parts[1])) {
      return InkbunnyLink(kind: 'user', username: parts[1]);
    }
    return null;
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
    this.favsUsername,
    this.unread = false,
    this.exactPhrase = false,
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

  /// `fav:<username>`: resolved to the numeric id from the
  /// artist page's watch widget (§335 HAR) before searching.
  final String? favsUsername;

  /// §335 Post Updates: `unread_submissions=yes` on the
  /// signed API session (new submissions from watched
  /// artists). Needs username + password sign-in (§758).
  final bool unread;

  /// Quoted phrase search (`string_join_type=exact`, §335 HAR).
  final bool exactPhrase;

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
/// - `fav:<numeric user id>` / `fav:<username>`: that user's
///   favorites (username resolved via the artist page, §335)
/// - `inkbunny:unread`: Post Updates (signed API only)
/// - `rating:s|q|e`, `-tag`: filtered locally
/// - `type:image|video|music|reading|web`: submission types
/// - `order:date|views|favs|score|rank|hot|trending`: API
///   orderby (§1322: Hot sends `order:rank`, which used to
///   fall back to newest and repeat Home)
/// - `scraps:only|no|both`
InkbunnySearchQuery inkbunnySearchQuery(String tags) {
  String? username;
  int? postId;
  int? poolId;
  int? favsUserId;
  String? favsUsername;
  bool unread = false;
  bool exactPhrase = false;
  String? rating;
  String orderBy = 'create_datetime';
  String scraps = 'both';
  bool children = false;
  final List<int> types = [];
  final List<String> contentTypes = [];
  final List<String> words = [];
  final List<String> excluded = [];

  final RegExpMatch? phrase = RegExp(r'"([^"]+)"').firstMatch(tags);
  if (phrase != null) {
    exactPhrase = true;
    words.add(phrase.group(1)!.trim());
    tags = tags.replaceFirst(phrase.group(0)!, ' ');
  }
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
    } else if (lower == 'inkbunny:unread' || lower == 'unread:me') {
      unread = true;
    } else if (lower.startsWith('fav:')) {
      final String value = token.substring(4).trim();
      favsUserId = int.tryParse(value);
      if (favsUserId == null && _isInkbunnyUsername(value)) {
        favsUsername = value;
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
        'favs' || 'score' || 'fav' || 'rank' || 'hot' || 'trending' => 'favs',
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
      : favsUserId != null || favsUsername != null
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
    favsUsername: favsUsername,
    unread: unread,
    exactPhrase: exactPhrase,
    rating: rating,
    orderBy: orderBy,
    types: types,
    contentTypes: contentTypes,
    excludedTags: excluded,
    scraps: scraps,
  );
}

/// One API session (§758): guest by default, a stored
/// `sid` from a previous password login, or a transient
/// [password] used once to mint a fresh sid (never stored
/// by this class beyond the login call). An expired sid
/// (error 1/2) re-logs in only when a password is at hand;
/// with a stored sid alone it asks for sign-in again.
class InkbunnySession {
  InkbunnySession(
    this.dio, {
    this.username,
    String? sid,
    this.password,
    int? userId,
  }) : _sid = (sid ?? '').trim().isEmpty ? null : sid!.trim(),
       userId = userId;

  final Dio dio;
  final String? username;

  /// Transient account password for `api_login.php` only.
  final String? password;

  bool get _hasUsername => (username ?? '').trim().isNotEmpty;
  bool get signedIn =>
      _hasUsername && (_sid != null || (password ?? '').isNotEmpty);
  String? _sid;
  Future<String>? _loginInFlight;

  /// Current sid after login, for the caller to persist
  /// (the password itself is never persisted, §758).
  String? get sid => _sid;

  /// Rating mask reported by `api_login.php`, when present.
  String? ratingsMask;

  /// §503: force one fresh login for media sid refresh.
  /// A stored sid with no password cannot mint a new one,
  /// so it is handed back as-is.
  Future<String?> refreshMediaSid() async {
    if (signedIn && (password ?? '').isEmpty) return _sid;
    _sid = null;
    return _login();
  }

  /// Numeric id of the signed-in account when `api_login.php`
  /// reports it; null for guest / older answers.
  int? userId;

  /// Ensures login ran, then returns [userId] (may stay null).
  Future<int?> ownUserId({CancelToken? cancelToken}) async {
    await _login(cancelToken: cancelToken);
    return userId;
  }

  /// Logs in with the transient password and returns the
  /// sid/user id to store (§758 sign-in save path).
  Future<({String sid, int? userId, String? ratingsMask})> loginWithPassword({
    CancelToken? cancelToken,
  }) async {
    _sid = null;
    final String sid = await _login(cancelToken: cancelToken);
    return (sid: sid, userId: userId, ratingsMask: ratingsMask);
  }

  /// Best-effort `api_logout.php` for a stored sid (§758).
  Future<void> logout({CancelToken? cancelToken}) async {
    final String? sid = _sid;
    _sid = null;
    if (sid == null) return;
    try {
      await _request(
        'api_logout.php',
        query: const {'output_mode': 'json'},
        sid: sid,
        cancelToken: cancelToken,
      );
    } on InkbunnyException {
      // Already expired / unreachable: local clear stands.
    }
  }

  Future<String> _login({CancelToken? cancelToken}) {
    final String? sid = _sid;
    if (sid != null) {
      registerInkbunnyMediaSid(
        sid,
        signedIn: signedIn,
        refresher: refreshMediaSid,
      );
      return Future.value(sid);
    }
    return _loginInFlight ??= _doLogin(
      cancelToken: cancelToken,
    ).whenComplete(() => _loginInFlight = null);
  }

  Future<String> _doLogin({CancelToken? cancelToken}) async {
    final bool withPassword = _hasUsername && (password ?? '').isNotEmpty;
    final Map<String, dynamic> data;
    try {
      data = await _request(
        'api_login.php',
        data: {
          'username': withPassword ? username!.trim() : 'guest',
          'password': withPassword ? password! : '',
          'output_mode': 'json',
        },
        post: true,
        cancelToken: cancelToken,
      );
    } on InkbunnyException catch (e) {
      if (withPassword && (e.errorCode == 0 || e.errorCode == 1)) {
        throw const InkbunnyException(
          'Inkbunny refused that sign-in: check the username '
          'and password, and make sure "Enable API Access" '
          'is on in your Inkbunny Account Settings. There '
          'is no API key; referral codes are invites, not '
          'credentials.',
          errorCode: 0,
        );
      }
      rethrow;
    }
    final Object? sid = data['sid'];
    if (sid is! String || sid.isEmpty) {
      throw const InkbunnyException(
        'Inkbunny login did not return a session. '
        'Try again later.',
      );
    }
    _sid = sid;
    final Object? rawId = data['user_id'];
    userId = rawId is num ? rawId.round() : int.tryParse('$rawId');
    ratingsMask = data['ratingsmask']?.toString();
    // §503: signed-in sid wins over guest; the refresher
    // lets a failed private image force one fresh login.
    registerInkbunnyMediaSid(
      sid,
      signedIn: withPassword,
      refresher: refreshMediaSid,
    );
    if (withPassword) return sid;
    // Widen only this throwaway guest session so NSFW-on can
    // see what the site allows guests to see; the app filters
    // locally for NSFW-off. Session-only: no account exists
    // here and nothing is saved to one. (`api_userrating`
    // is guest-only per the API wiki, §758.)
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
      if (e.errorCode != 1 && e.errorCode != 2) rethrow;
      if (signedIn && (password ?? '').isEmpty) {
        // §758: stored sid expired and no password is kept,
        // so ask for sign-in again instead of silently
        // dropping to guest (which would lose favourites /
        // Post Updates without saying so).
        _sid = null;
        throw const InkbunnyException(inkbunnySessionExpiredHelp, errorCode: 2);
      }
      // Expired sid with a password (or guest): one fresh
      // login, one retry.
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

/// §335 website session: a non-transport cookie is stored;
/// readiness still needs a signed page proof (below).
bool hasInkbunnySession(Map<String, String>? headers) {
  if (headers == null) return false;
  String? cookie;
  for (final MapEntry<String, String> entry in headers.entries) {
    if (entry.key.toLowerCase() == 'cookie') cookie = entry.value;
  }
  if (cookie == null || cookie.isEmpty) return false;
  for (final String pair in cookie.split(';')) {
    final int split = pair.indexOf('=');
    if (split <= 0) continue;
    final String name = pair.substring(0, split).trim().toLowerCase();
    final String value = pair.substring(split + 1).trim();
    if (value.isEmpty) continue;
    if (name.contains('csrf') ||
        name.startsWith('cf_') ||
        name.contains('preference') ||
        name.contains('rating')) {
      continue;
    }
    return true;
  }
  return false;
}

/// §1020: the saved website-session cookie, whatever
/// capitalization it was stored under, for the explicit
/// Cookie header on fav/watch page reads and writes —
/// the PawPalz §984 belt: never rely on base headers
/// alone to carry the session.
String? inkbunnyCookieHeader(Map<String, String>? headers) {
  if (headers == null) return null;
  for (final MapEntry<String, String> entry in headers.entries) {
    if (entry.key.toLowerCase() == 'cookie' && entry.value.trim().isNotEmpty) {
      return entry.value;
    }
  }
  return null;
}

/// Manual-save proof (§335 HAR): cookie plus a signed page —
/// the unread-submissions link and page token only render
/// signed in; the account's own profile link confirms who.
/// Cookie alone never lights the checkmark.
bool inkbunnyCaptureSessionReady({
  required Map<String, String> cookies,
  required String? pageHtml,
  String? expectedUsername,
}) {
  final bool hasCookie = cookies.entries.any(
    (entry) =>
        entry.value.isNotEmpty &&
        !entry.key.toLowerCase().contains('csrf') &&
        !entry.key.toLowerCase().startsWith('cf_'),
  );
  if (!hasCookie || pageHtml == null) return false;
  if (!pageHtml.contains('submissionsunread_process.php') ||
      !pageHtml.contains('general-global_token')) {
    return false;
  }
  final String user = (expectedUsername ?? '').trim().toLowerCase();
  // §1166: probe hrefs are absolute and the stored username's
  // case need not match the site's; compare lowercased.
  final String html = pageHtml.toLowerCase();
  return user.isEmpty ||
      html.contains('/$user"') ||
      html.contains("/$user'") ||
      html.contains('inkbunny.net/$user');
}

const String inkbunnyLoginUrl = 'https://inkbunny.net/login.php';

/// §1166 amendment (Okami 2026-12-29 23:03 CST, PC:
/// «Y no se quedo guardada la sesion»): reopening capture
/// always landed on the guest Login form. With a stored
/// session the seeded jar (§1158) must open the signed
/// home, where the unread link + page token prove the
/// login and Confirm can light to re-save; login.php is
/// only for no stored session. Nothing was saved in the
/// reported attempt because Confirm never lit (§1166
/// base), so the per-attempt jar was discarded on leave
/// and no already-saved banner showed.
String inkbunnyCaptureInitialUrl({required bool hasStoredSession}) =>
    hasStoredSession ? inkbunnyBaseUrl : inkbunnyLoginUrl;

/// §1166 amendment: Inkbunny rejected the login POST
/// because the form token no longer matched the session
/// cookie in the jar («Invalid request. Did you
/// login/logout after loading the previous page?»,
/// destination /login_process.php). The page is a dead
/// end — its token can never succeed — so capture reloads
/// a fresh login.php once, minting a matching token+cookie
/// pair, instead of leaving Okami on the error.
bool inkbunnyCaptureInvalidRequest({String? pageHtml, String? pageUrl}) {
  final String html = (pageHtml ?? '').toLowerCase();
  if (!html.contains('invalid request')) return false;
  return html.contains('login/logout after loading') ||
      html.contains('login_process.php') ||
      (pageUrl ?? '').contains('login_process.php');
}

/// Page token (`general-global_token` hidden input, §335
/// HAR). Memory only: never logged or persisted.
String? inkbunnyPageToken(String html) {
  // §1020: attribute order is the site's choice — value
  // may precede id.
  final RegExpMatch? match =
      RegExp(
        r"""id=['"]general-global_token['"][^>]*value=['"]([^'"]+)['"]""",
      ).firstMatch(html) ??
      RegExp(
        r"""value=['"]([^'"]+)['"][^>]*id=['"]general-global_token['"]""",
      ).firstMatch(html);
  final String? token = match?.group(1)?.trim();
  return token == null || token.isEmpty ? null : token;
}

bool _inkbunnyHidden(String tag) =>
    RegExp(r'display:\s*none').hasMatch(tag.toLowerCase());

/// Watch widget on artist/post pages (§335 HAR):
/// `watch_button user_id=<id>` hidden while watching,
/// `unwatch_button` hidden while not watching.
({int userId, bool watching})? inkbunnyWatchState(String html) {
  final RegExpMatch? watch = RegExp(
    r"""<span[^>]*id=['"]watch_button['"][^>]*>""",
  ).firstMatch(html);
  if (watch == null) return null;
  final String tag = watch.group(0)!;
  final int? userId = int.tryParse(
    RegExp(r"""user_id=['"](\d+)['"]""").firstMatch(tag)?.group(1) ?? '',
  );
  if (userId == null) return null;
  return (userId: userId, watching: _inkbunnyHidden(tag));
}

/// Fav state on a submission page (§335 HAR):
/// `fav_block_remove` visible = favorited, hidden = not.
/// Null when the page offers no fav widget (guest).
bool? inkbunnyFavState(String html) {
  final RegExpMatch? remove = RegExp(
    r"""<[a-z]+[^>]*id=['"]fav_block_remove['"][^>]*>""",
  ).firstMatch(html);
  if (remove == null) return null;
  return !_inkbunnyHidden(remove.group(0)!);
}

/// Own numeric id from the signed profile page (§335 HAR
/// `profile.php` carries `user_id` fields).
int? inkbunnyOwnUserId(String html) {
  final RegExpMatch? match = RegExp(
    r"""user_id['"]?(?:\s*[:=]\s*['"]?|\s+value=['"])(\d+)""",
  ).firstMatch(html);
  return int.tryParse(match?.group(1) ?? '');
}

/// One followed artist row (watch list / members pages).
class InkbunnyFollow {
  const InkbunnyFollow({required this.username, this.avatarUrl});

  final String username;
  final String? avatarUrl;
}

/// Members/watch-list rows (§335 HAR `usersviewall.php`):
/// `widget_userNameSmall` link + preceding usericon image.
List<InkbunnyFollow> inkbunnyMembersHtml(String html, {String? exclude}) {
  final List<InkbunnyFollow> follows = [];
  final Set<String> seen = {};
  final RegExp row = RegExp(
    r"""(?:usericons/(?:tiny|small|large)/[^'"]*?_([A-Za-z0-9_-]+)_[^'"]*?['"][^>]*>.*?)?widget_userNameSmall[^>]*href=['"]/([A-Za-z0-9_-]+)['"][^>]*>([^<]+)</a>""",
    dotAll: true,
  );
  // Avatar by username from any usericon on the page.
  final Map<String, String> avatars = {};
  for (final RegExpMatch icon in RegExp(
    r"""src=['"](https://[^'"]*usericons/[^'"]*?_([A-Za-z0-9_-]+)_[^'"]*)['"]""",
  ).allMatches(html)) {
    avatars.putIfAbsent(icon.group(2)!.toLowerCase(), () => icon.group(1)!);
  }
  for (final RegExpMatch match in row.allMatches(html)) {
    final String username = match.group(2)!;
    final String key = username.toLowerCase();
    if (!_isInkbunnyUsername(username)) continue;
    if (exclude != null && key == exclude.toLowerCase()) continue;
    if (!seen.add(key)) continue;
    follows.add(InkbunnyFollow(username: username, avatarUrl: avatars[key]));
  }
  return follows;
}

/// §335 write confirmation: `/*-secure- {"success":"yes"} */`.
bool inkbunnyWriteConfirmed(String body) =>
    body.contains('"success":"yes"') || body.contains("'success':'yes'");

/// §1141 (Okami 2026-12-28 11:42 CST, PC: «Inkbunny da
/// error al dar like», «Failed to add Post #4012050 to
/// favorites»): the fav write only replayed the saved
/// cookie through Dio, so a stale/walled jar failed
/// while the embedded browser session (§1135 desktop
/// capture) could still be live — the Pixiv §1139 /
/// nhentai §1064 shape. Hidden leg: same §335 HAR
/// route run as a page script standing on the
/// submission page; token and cookies never leave
/// the page, only the outcome rides the envelope.
/// Set operation (add/remove), never a toggle, so
/// the retry cannot double-flip.
String inkbunnyFavoriteHiddenScript({
  required int submissionId,
  required bool favorite,
}) =>
    '''
    let outcome = 'error';
    let status = 0;
    try {
      const tokenEl = document.getElementById('general-global_token');
      const removeEl = document.getElementById('fav_block_remove');
      const token = tokenEl ? (tokenEl.value || '') : '';
      if (!token || !removeEl) {
        outcome = 'no-widget';
      } else {
        const hidden = removeEl.style.display === 'none' ||
          getComputedStyle(removeEl).display === 'none';
        const isFav = !hidden;
        if (isFav === ${favorite ? 'true' : 'false'}) {
          outcome = 'already';
        } else {
          const form = new URLSearchParams();
          form.set('token', token);
          form.set('stars', ${favorite ? "'3'" : "''"});
          form.set('add', ${favorite ? "'true'" : "''"});
          form.set('remove', ${favorite ? "''" : "'true'"});
          form.set('submission_id', '$submissionId');
          const res = await fetch('/submissionfav_process.php', {
            method: 'POST',
            credentials: 'include',
            headers: { 'x-requested-with': 'XMLHttpRequest' },
            body: form,
          });
          status = res.status;
          const text = await res.text();
          outcome = (res.ok &&
            (text.includes('"success":"yes"') ||
             text.includes("'success':'yes'")))
            ? 'ok' : 'unconfirmed';
        }
      }
    } catch (e) {
      outcome = 'error';
      status = 0;
    }
    post(JSON.stringify({ outcome: outcome, status: status }));
    ''';

/// §1141: parse the hidden-leg envelope tolerantly;
/// anything unreadable is 'error', never a synced
/// heart dressed up from a transport answer.
String inkbunnyFavoriteHiddenOutcome(String envelope) {
  try {
    final Object? decoded = jsonDecode(envelope);
    if (decoded is Map) {
      final String outcome = decoded['outcome']?.toString() ?? '';
      if (const {
        'ok',
        'already',
        'no-widget',
        'unconfirmed',
      }.contains(outcome)) {
        return outcome;
      }
    }
  } on Object {
    // fall through
  }
  return 'error';
}

InkbunnySession? _inkbunnyGuestMediaSession;

/// §503: a private Inkbunny image can paint before any API
/// call logged in (bookmark restored after restart). Register
/// a guest refresher so the image layer can mint a sid on
/// demand; a signed-in login later replaces it (signed wins).
void ensureInkbunnyMediaRefresher() {
  registerInkbunnyMediaSid(
    null,
    refresher: () {
      final InkbunnySession session = _inkbunnyGuestMediaSession ??=
          InkbunnySession(Dio());
      return session.refreshMediaSid();
    },
  );
}
