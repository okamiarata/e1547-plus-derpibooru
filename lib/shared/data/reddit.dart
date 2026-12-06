import 'dart:async';

import 'package:dio/dio.dart';

/// Reddit guest Gallery support.
///
/// The adapter reads the public JSON listings on
/// `old.reddit.com` (`/r/<subreddit>/<sort>.json`,
/// `/r/<subreddit>/search.json`, `/comments/<id>.json`,
/// `/user/<name>/submitted.json`). Okami verified those endpoints
/// from his phone for both SFW and NSFW subreddits; datacenter IPs
/// can still receive Reddit's bot wall, so failures are surfaced
/// honestly instead of being hidden behind a generic load error.
///
/// This is deliberately guest-only. No OAuth client credentials
/// are shipped or invented, and no account write (vote/save) is
/// attempted. The configured subreddit is per-identity config in
/// the headers map, like Twitter's Nitter instance, and is never
/// sent as an HTTP header.
const String redditBaseUrl = 'https://old.reddit.com';
const String redditCanonicalBaseUrl = 'https://www.reddit.com';
const String redditDefaultSubreddit = 'furry';
const String redditSubredditHeader = 'X-Reddit-Subreddit';
const String redditUserAgent = 'android:net.e1547.fluffyhoof:21.2.1';

const String redditBlockedHelp =
    'Reddit blocked the guest JSON request from this connection. '
    'Guest reading works on some residential/mobile connections '
    'but Reddit may wall it off; try again later or on another '
    'connection.';

typedef RedditDelay = Future<void> Function(Duration duration);

bool isRedditHost(String host) {
  final String name = _normalizedHostName(host);
  return name == 'reddit.com' || name == 'redd.it';
}

String _normalizedHostName(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first;
  }
  for (final String prefix in const ['www.', 'old.', 'm.', 'np.', 'sh.']) {
    if (name.startsWith(prefix)) {
      name = name.substring(prefix.length);
      break;
    }
  }
  return name;
}

/// Normalizes `r/furry`, `/r/furry/`, `furry`, or a subreddit URL
/// to the bare name. Returns null for names Reddit cannot use.
String? normalizeRedditSubreddit(String? value) {
  if (value == null) return null;
  String name = value.trim();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty && isRedditHost(uri.host)) {
    final List<String> segments = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    if (segments.length >= 2 && segments.first.toLowerCase() == 'r') {
      name = segments[1];
    }
  }
  name = name
      .replaceFirst(RegExp(r'^/?r/', caseSensitive: false), '')
      .replaceAll(RegExp(r'^/+|/+$'), '')
      .trim();
  if (!RegExp(r'^[A-Za-z0-9_]{2,21}$').hasMatch(name)) return null;
  return name;
}

String redditConfiguredSubreddit(Map<String, String>? headers) =>
    normalizeRedditSubreddit(headers?[redditSubredditHeader]) ??
    redditDefaultSubreddit;

class RedditException implements Exception {
  const RedditException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class RedditBlockedException extends RedditException {
  const RedditBlockedException([super.message = redditBlockedHelp])
    : super(statusCode: 403);
}

class RedditRateLimitException extends RedditException {
  const RedditRateLimitException({this.retryAfter})
    : super(
        'Reddit rate-limited the guest request. '
        'Wait a bit and try again.',
        statusCode: 429,
      );

  final Duration? retryAfter;
}

/// Reddit post ids are base36. Decoding one gives a stable Dart
/// int without a hash registry; encoding restores the canonical
/// id after an app restart.
int? redditPostNumericId(String base36Id) {
  final String id = base36Id.trim().toLowerCase().replaceFirst('t3_', '');
  if (!RegExp(r'^[0-9a-z]+$').hasMatch(id)) return null;
  return int.tryParse(id, radix: 36);
}

String redditBase36Id(int numericId) => numericId.toRadixString(36);

/// Gallery page 0 is the submission itself. Later pages use a
/// synthetic child id, mirroring Pixiv multi-page works.
int redditGalleryPagePostId(int parentId, int page) =>
    page <= 0 ? parentId : parentId * 1000 + page;

({int parentId, int page})? redditDecodeGalleryPagePostId(int postId) {
  // Current Reddit parent ids are around 3.7e9. A child is three
  // orders larger; this threshold leaves ample parent growth.
  if (postId <= 100000000000) return null;
  final int page = postId % 1000;
  if (page <= 0) return null;
  return (parentId: postId ~/ 1000, page: page);
}

int redditUserNumericId(String username) {
  int hash = 0x811c9dc5;
  final String key = username.trim().toLowerCase();
  for (int i = 0; i < key.length; i++) {
    hash ^= key.codeUnitAt(i);
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash;
}

class RedditLink {
  const RedditLink({
    required this.kind,
    this.postId,
    this.subreddit,
    this.username,
    this.slug,
  });

  /// `post`, `user`, or `subreddit`.
  final String kind;
  final String? postId;
  final String? subreddit;
  final String? username;
  final String? slug;

  int? get numericPostId =>
      postId == null ? null : redditPostNumericId(postId!);

  String get url => switch (kind) {
    'user' => redditUserUrl(username!),
    'subreddit' => redditSubredditUrl(subreddit!),
    _ => redditPostUrl(postId!, subreddit: subreddit, slug: slug),
  };
}

String redditPostUrl(String postId, {String? subreddit, String? slug}) {
  final String id = postId.toLowerCase().replaceFirst('t3_', '');
  if (subreddit != null && subreddit.isNotEmpty) {
    final String suffix = slug == null || slug.isEmpty ? '' : '/$slug';
    return '$redditCanonicalBaseUrl/r/$subreddit/comments/$id$suffix/';
  }
  return '$redditCanonicalBaseUrl/comments/$id/';
}

String redditUserUrl(String username) =>
    '$redditCanonicalBaseUrl/user/$username/';

String redditSubredditUrl(String subreddit) =>
    '$redditCanonicalBaseUrl/r/$subreddit/';

RedditLink? parseRedditLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  final String host = uri.host.toLowerCase();
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .map(Uri.decodeComponent)
      .toList();
  if (host == 'redd.it') {
    if (segments.isEmpty || redditPostNumericId(segments.first) == null) {
      return null;
    }
    return RedditLink(kind: 'post', postId: segments.first.toLowerCase());
  }
  if (!isRedditHost(host)) return null;
  if (segments.length >= 2 &&
      (segments[0] == 'user' || segments[0] == 'u') &&
      segments[1].isNotEmpty) {
    return RedditLink(kind: 'user', username: segments[1]);
  }
  if (segments.length >= 2 && segments[0] == 'r') {
    final String? subreddit = normalizeRedditSubreddit(segments[1]);
    if (subreddit == null) return null;
    if (segments.length >= 4 &&
        (segments[2] == 'comments' || segments[2] == 'gallery') &&
        redditPostNumericId(segments[3]) != null) {
      return RedditLink(
        kind: 'post',
        postId: segments[3].toLowerCase(),
        subreddit: subreddit,
        slug: segments.length >= 5 ? segments[4] : null,
      );
    }
    return RedditLink(kind: 'subreddit', subreddit: subreddit);
  }
  if (segments.length >= 2 &&
      (segments[0] == 'comments' || segments[0] == 'gallery') &&
      redditPostNumericId(segments[1]) != null) {
    return RedditLink(kind: 'post', postId: segments[1].toLowerCase());
  }
  return null;
}

enum RedditQueryKind { listing, search, author, post, galleryChildren }

class RedditSearchQuery {
  const RedditSearchQuery({
    required this.kind,
    required this.subreddit,
    this.sort = 'hot',
    this.time = 'day',
    this.query = '',
    this.username,
    this.postId,
    this.rating,
  });

  final RedditQueryKind kind;
  final String subreddit;
  final String sort;
  final String time;
  final String query;
  final String? username;
  final int? postId;

  /// `s` or `e`, filtered from Reddit's `over_18` flag.
  final String? rating;
}

/// Translates the Gallery tag box to Reddit guest JSON.
///
/// - empty: configured subreddit, hot
/// - `r/<sub>` / `subreddit:<sub>`: that subreddit
/// - plain words: search in the selected/configured subreddit
/// - `order:hot|new|top|rising|controversial`, `top:day|week|...`
/// - `user:<name>` / `uploader:<name>`: submitted posts
/// - `id:<base36-or-numeric>`, `parent:<id>`: detail/gallery pages
/// - `rating:s|e`: client-side `over_18` filter
RedditSearchQuery redditSearchQuery(
  String tags, {
  required String configuredSubreddit,
}) {
  String subreddit = configuredSubreddit;
  String sort = 'hot';
  String time = 'day';
  String? username;
  int? postId;
  bool children = false;
  String? rating;
  final List<String> words = [];

  for (final String raw in tags.trim().split(RegExp(r'\s+'))) {
    if (raw.isEmpty) continue;
    final String token = raw.trim();
    final String lower = token.toLowerCase();
    if (lower.startsWith('r/')) {
      subreddit = normalizeRedditSubreddit(token) ?? subreddit;
    } else if (lower.startsWith('subreddit:')) {
      subreddit =
          normalizeRedditSubreddit(token.substring('subreddit:'.length)) ??
          subreddit;
    } else if (lower.startsWith('order:')) {
      final String value = lower.substring('order:'.length);
      if (value == 'rank') {
        sort = 'hot';
      } else if (value == 'score') {
        sort = 'top';
      } else if (const {
        'hot',
        'new',
        'top',
        'rising',
        'controversial',
      }.contains(value)) {
        sort = value;
      }
    } else if (lower.startsWith('top:')) {
      final String value = lower.substring('top:'.length);
      if (const {
        'hour',
        'day',
        'week',
        'month',
        'year',
        'all',
      }.contains(value)) {
        sort = 'top';
        time = value;
      }
    } else if (lower.startsWith('fav:')) {
      throw const RedditException(
        'Reddit favorites need an account; this guest source '
        'cannot read them.',
      );
    } else if (lower.startsWith('user:') || lower.startsWith('uploader:')) {
      username = token.substring(token.indexOf(':') + 1).replaceFirst('@', '');
    } else if (lower.startsWith('id:')) {
      final String value = token.substring(3);
      postId = redditPostNumericId(value) ?? int.tryParse(value);
    } else if (lower.startsWith('parent:')) {
      final String value = token.substring('parent:'.length);
      postId = redditPostNumericId(value) ?? int.tryParse(value);
      children = true;
    } else if (lower == 'rating:s' || lower == '-rating:e') {
      rating = 's';
    } else if (lower == 'rating:e') {
      rating = 'e';
    } else if (!lower.contains(':')) {
      words.add(token.replaceAll('_', ' '));
    }
  }

  if (postId != null) {
    return RedditSearchQuery(
      kind: children ? RedditQueryKind.galleryChildren : RedditQueryKind.post,
      subreddit: subreddit,
      postId: postId,
      rating: rating,
    );
  }
  if (username != null && username.isNotEmpty) {
    return RedditSearchQuery(
      kind: RedditQueryKind.author,
      subreddit: subreddit,
      username: username,
      sort: sort == 'hot' ? 'new' : sort,
      time: time,
      rating: rating,
    );
  }
  return RedditSearchQuery(
    kind: words.isEmpty ? RedditQueryKind.listing : RedditQueryKind.search,
    subreddit: subreddit,
    sort: sort,
    time: time,
    query: words.join(' '),
    rating: rating,
  );
}

DateTime? _lastRedditRequestAt;
Future<void> _redditPacing = Future<void>.value();

/// One paced guest JSON GET. Requests are serialized with at
/// least one second between starts; a 429 is retried once when
/// `Retry-After` asks for five seconds or less. A 403/bot wall is
/// never retried aggressively.
Future<Object?> redditJsonGet(
  Dio dio,
  String path, {
  Map<String, dynamic>? queryParameters,
  CancelToken? cancelToken,
  RedditDelay? delay,
}) {
  final Future<Object?> result = _redditPacing.then(
    (_) => _redditJsonGetOnce(
      dio,
      path,
      queryParameters: queryParameters,
      cancelToken: cancelToken,
      delay: delay,
    ),
  );
  _redditPacing = result.then<void>((_) {}, onError: (_) {});
  return result;
}

Future<Object?> _redditJsonGetOnce(
  Dio dio,
  String path, {
  Map<String, dynamic>? queryParameters,
  CancelToken? cancelToken,
  RedditDelay? delay,
  bool retriedRateLimit = false,
}) async {
  final RedditDelay wait = delay ?? Future.delayed;
  final DateTime now = DateTime.now();
  final DateTime? last = _lastRedditRequestAt;
  if (last != null) {
    final Duration elapsed = now.difference(last);
    const Duration minimum = Duration(seconds: 1);
    if (elapsed < minimum) await wait(minimum - elapsed);
  }
  _lastRedditRequestAt = DateTime.now();

  final Response response;
  try {
    response = await dio.get(
      '$redditBaseUrl$path',
      queryParameters: {'raw_json': 1, ...?queryParameters},
      cancelToken: cancelToken,
      options: Options(
        headers: const {
          'Accept': 'application/json',
          'User-Agent': redditUserAgent,
        },
        validateStatus: (status) => status != null && status < 500,
      ),
    );
  } on DioException catch (e) {
    final int? status = e.response?.statusCode;
    if (status == 403) throw const RedditBlockedException();
    if (status == 429) {
      throw RedditRateLimitException(
        retryAfter: _retryAfter(e.response?.headers),
      );
    }
    throw RedditException(
      'Could not reach Reddit${status != null ? ' (HTTP $status)' : ''}. '
      'Check your connection and try again.',
      statusCode: status,
    );
  }

  final int status = response.statusCode ?? 200;
  if (status == 403) throw const RedditBlockedException();
  if (status == 429) {
    final Duration? retryAfter = _retryAfter(response.headers);
    if (!retriedRateLimit &&
        retryAfter != null &&
        retryAfter <= const Duration(seconds: 5)) {
      await wait(retryAfter);
      return _redditJsonGetOnce(
        dio,
        path,
        queryParameters: queryParameters,
        cancelToken: cancelToken,
        delay: delay,
        retriedRateLimit: true,
      );
    }
    throw RedditRateLimitException(retryAfter: retryAfter);
  }
  if (status == 404) {
    throw const RedditException(
      'Reddit could not find that subreddit, user, or post.',
      statusCode: 404,
    );
  }
  if (status >= 400) {
    throw RedditException(
      'Reddit answered HTTP $status. Try again later.',
      statusCode: status,
    );
  }
  final Object? data = response.data;
  if (data is String) {
    final String lower = data.toLowerCase();
    if (lower.contains('whoa there') ||
        lower.contains('blocked') ||
        lower.contains('welcome to reddit') ||
        lower.contains('<html')) {
      throw const RedditBlockedException();
    }
    throw const RedditException(
      'Reddit answered with a page instead of guest JSON. '
      'Try again later.',
    );
  }
  if (data is Map && data['error'] != null) {
    final int? error = int.tryParse(data['error'].toString());
    if (error == 403) throw const RedditBlockedException();
    if (error == 429) throw const RedditRateLimitException();
    throw RedditException(
      'Reddit: ${data['message'] ?? 'request failed'}',
      statusCode: error,
    );
  }
  return data;
}

Duration? _retryAfter(Headers? headers) {
  final String? value = headers?.value('retry-after');
  if (value == null) return null;
  final int? seconds = int.tryParse(value.trim());
  if (seconds != null) return Duration(seconds: seconds.clamp(0, 3600));
  final DateTime? date = DateTime.tryParse(value);
  if (date == null) return null;
  final Duration duration = date.difference(DateTime.now().toUtc());
  return duration.isNegative ? Duration.zero : duration;
}
