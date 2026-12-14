/// Twitter / X (x.com) support.
///
/// Twitter has no free official API for the app to use (the X API
/// v2 is pay-per-use with prepaid credits since February 2026, and
/// there is no free tier for new developers), so the adapter reads
/// Twitter through two community proxies instead — see TWITTER.md:
///
/// - **Search** goes through a **Nitter instance** (the archived
///   zedeus/nitter, or a Teapot/Teapawt fork): `GET
///   {instance}/search?f=tweets&q=...`, parsed back into e1547
///   posts from the instance's HTML (`div.timeline-item`, the exact
///   markup in `src/views/tweet.nim`). The instance is
///   user-configurable per identity (stored in the identity's
///   headers, like the Philomena API key — never sent as a header),
///   because instances die, get rate-limited and answer bot
///   challenges all the time.
/// - **Profiles, single tweets, threads and trends** go through
///   **FxTwitter v2** (`https://api.fxtwitter.com`, no auth):
///   `/2/profile/{handle}`, `/2/profile/{handle}/statuses`,
///   `/2/status/{id}`, `/2/thread/{id}`, `/2/trends`.
///
/// The source is read-only and guest-only: there is no account, no
/// likes, no posting, no DMs, no follows. The identity's status
/// dot is always green — a guest Twitter identity is fully set up.

library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

/// Whether [host] (a full URL such as `https://x.com`, or a bare
/// hostname) is a Twitter/X host.
bool isTwitterHost(String host) {
  final String name = _normalizedHostName(host);
  return name == 'x.com' || name == 'twitter.com';
}

String _normalizedHostName(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    // Bare hostname without a scheme: Uri puts it in the path.
    name = name.split('/').first;
  }
  if (name.startsWith('www.')) {
    name = name.substring(4);
  }
  return name;
}

/// Hosts whose status/profile links resolve inside the app.
const Set<String> twitterLinkHosts = {
  'x.com',
  'twitter.com',
  'mobile.twitter.com',
  'fxtwitter.com',
  'vxtwitter.com',
  'fixupx.com',
};

/// FxTwitter v2 API base URL (no auth, no account).
const String fxTwitterApiBase = 'https://api.fxtwitter.com';

/// The Nitter instance search runs against, stored in the
/// identity's headers map under this key. It is per-identity
/// config, not a credential: it is never sent as an HTTP header
/// (stripped in `createDefaultDio`, like the Philomena API key),
/// and the client reads it back through [twitterNitterInstance].
const String twitterNitterInstanceHeader = 'X-Twitter-Nitter-Instance';

/// Per-instance Nitter cookies (challenge clearances) stored in
/// the identity's headers map as a JSON object of
/// host -> Cookie header value. Per-identity config, never sent
/// as a header itself (stripped in `createDefaultDio`); the
/// search code sends each instance only its own cookies.
const String twitterNitterCookiesHeader = 'X-Twitter-Nitter-Cookies';

/// Phone-verified instance capabilities (Okami, 2026-12-06,
/// Nitterium + FluffyHoofs). Only these two answer general
/// search/lists at all, and both gate it behind a challenge:
/// nitter.click behind a click-to-continue link (followed once
/// by Dio, cookie kept), shitter.thepixora.com behind a human
/// captcha (never automated — the visible WebView resolver
/// captures its cookie). The default is nitter.click: the old
/// default nohup.cz no longer loads even profiles on the phone.
const String twitterDefaultNitterInstance = 'https://nitter.click';

const List<String> twitterNitterSearchInstances = [
  'https://nitter.click',
  'https://shitter.thepixora.com',
];

/// Instances that only serve user profiles (no general search):
/// xitter.cf, nitter.netbub.com, xnologin.com (Anubis loader)
/// and shi.meowing.de ("Checking browser"). They are excluded
/// from search/list failover and never counted as a failure or
/// an empty result there.
const List<String> twitterNitterProfileOnlyInstances = [
  'https://xitter.cf',
  'https://nitter.netbub.com',
  'https://xnologin.com',
  'https://shi.meowing.de',
];

/// Instances that did not load at all on the phone, not even a
/// user profile. Excluded from failover until revalidated.
const List<String> twitterNitterDownInstances = [
  'https://nohup.cz',
  'https://nitter.jaydenha.uk',
];

/// Every known instance, search-capable first, for the form's
/// suggestion chips (labelled by capability there).
const List<String> twitterNitterInstanceSuggestions = [
  ...twitterNitterSearchInstances,
  ...twitterNitterProfileOnlyInstances,
  ...twitterNitterDownInstances,
];

/// Capability label of a known instance for the form chips, or
/// null for a custom instance.
String? twitterNitterInstanceCapability(String instance) {
  final String normalized = normalizeTwitterNitterInstance(instance);
  if (twitterNitterSearchInstances.contains(normalized)) return 'search';
  if (twitterNitterProfileOnlyInstances.contains(normalized)) {
    return 'profile only';
  }
  if (twitterNitterDownInstances.contains(normalized)) return 'down';
  return null;
}

/// The Nitter instance for [headers] (the stored value, or the
/// default when none is stored or the stored value is unusable).
String twitterNitterInstance(Map<String, String>? headers) =>
    normalizeTwitterNitterInstance(headers?[twitterNitterInstanceHeader]);

/// Normalizes a user-typed Nitter instance into a base URL
/// (`https://<host>`, no trailing slash), or the default when the
/// value is empty or has no usable host. Bare hostnames get
/// `https://` added; `http://` instances are kept as typed.
String normalizeTwitterNitterInstance(String? value) {
  final String trimmed = (value ?? '').trim();
  if (trimmed.isEmpty) return twitterDefaultNitterInstance;
  String withScheme = trimmed;
  if (!withScheme.contains('://')) {
    withScheme = 'https://$withScheme';
  }
  final Uri? uri = Uri.tryParse(withScheme);
  if (uri == null || uri.host.isEmpty) return twitterDefaultNitterInstance;
  // A host without a dot is not a real instance: a typo like
  // "not a url" parses with the spaces percent-encoded, so it must
  // be rejected instead of stored. (localhost is the exception —
  // the tests run a local Nitter stand-in on it.)
  if (!uri.host.contains('.') && uri.host != 'localhost') {
    return twitterDefaultNitterInstance;
  }
  String normalized = '${uri.scheme}://${uri.host}';
  if (uri.hasPort) normalized += ':${uri.port}';
  return normalized;
}

/// Whether an HTML page body is a Nitter bot-challenge page.
///
/// Instances challenge datacenter IPs and scrapers with a shield
/// page (`Checking your browser`, `/__shield/`), Anubis, or DogWAF
/// (`Prove You're Human`). A real browser with JavaScript passes
/// these after a few seconds of proof-of-work, which is why the
/// Nitter path can only be proven on a real device.
bool isNitterChallengeHtml(String html) => const [
  'Checking your browser',
  'Checking browser',
  '/__shield',
  'Anubis',
  "Making sure you're not a bot",
  "Prove You're Human",
  'To defend Nitter from evil bots',
  'refresh the challenge',
].any(html.contains);

/// The click-to-continue href of a nitter.click-style challenge
/// page ("To defend Nitter from evil bots, click here to
/// continue."), resolved against [instance], or null when the
/// page carries no such link. Dio follows it once and keeps the
/// cookie it sets; human captchas have no such link and are
/// never automated.
String? nitterContinueUrl(String html, String instance) {
  for (final RegExpMatch match in RegExp(
    r'<a[^>]+href="([^"]+)"[^>]*>(.*?)</a>',
    caseSensitive: false,
    dotAll: true,
  ).allMatches(html)) {
    final String text = match.group(2)!.replaceAll(RegExp(r'<[^>]+>'), '');
    if (text.contains('evil bots') || text.contains('click here to continue')) {
      final String href = match.group(1)!.replaceAll('&amp;', '&');
      return Uri.parse(instance).resolve(href).toString();
    }
  }
  return null;
}

/// Cookies captured per Nitter instance host, in memory. Seeded
/// from the identity's stored config at client creation and
/// folded back there by the Dio interceptor (see
/// `createDefaultDio`), so a solved challenge survives restarts.
final Map<String, Map<String, String>> _nitterCookies = {};

void twitterSeedNitterCookies(Map<String, String>? headers) {
  final String? raw = headers?[twitterNitterCookiesHeader];
  if (raw == null || raw.isEmpty) return;
  try {
    final Object? decoded = jsonDecode(raw);
    if (decoded is Map) {
      for (final MapEntry<dynamic, dynamic> entry in decoded.entries) {
        twitterRememberNitterCookieHeader(
          entry.key.toString(),
          entry.value.toString(),
        );
      }
    }
  } on Object catch (_) {
    // A corrupt stored value just means no remembered cookies.
  }
}

void twitterRememberNitterCookieHeader(String host, String cookieHeader) {
  final Map<String, String> jar = _nitterCookies.putIfAbsent(
    host.toLowerCase(),
    () => {},
  );
  for (final String pair in cookieHeader.split(';')) {
    final int split = pair.indexOf('=');
    if (split <= 0) continue;
    final String name = pair.substring(0, split).trim();
    final String value = pair.substring(split + 1).trim();
    if (name.isNotEmpty && value.isNotEmpty) jar[name] = value;
  }
}

void twitterRememberNitterSetCookies(String host, List<String>? setCookies) {
  if (setCookies == null) return;
  for (final String raw in setCookies) {
    twitterRememberNitterCookieHeader(host, raw.split(';').first);
  }
}

String? twitterNitterCookieHeader(String instance) {
  final Map<String, String>? jar =
      _nitterCookies[Uri.parse(instance).host.toLowerCase()];
  if (jar == null || jar.isEmpty) return null;
  return jar.entries.map((e) => '${e.key}=${e.value}').join('; ');
}

/// The stored-config JSON of every remembered instance cookie.
String twitterEncodeNitterCookies() => jsonEncode({
  for (final MapEntry<String, Map<String, String>> entry
      in _nitterCookies.entries)
    if (entry.value.isNotEmpty)
      entry.key: entry.value.entries
          .map((e) => '${e.key}=${e.value}')
          .join('; '),
});

/// Message shown when a Nitter instance does not answer a search:
/// the instance is down, rate-limited, or challenging. Twitter
/// through Nitter is not offered for now (2026-12-07) and there is
/// no instance field to change, so the message names Bluesky as
/// the offered alternative; the code and any existing identity
/// stay untouched.
const String twitterNitterInstanceHelp =
    'The Nitter instance did not answer the search. Instances go '
    'down and challenge often, and Twitter through Nitter is not '
    'offered for now — Bluesky is the offered alternative.';

/// Delay hook for Twitter retries/failover. Production waits for
/// real; tests record the requested delays instead of sleeping.
typedef TwitterRetryDelay = Future<void> Function(Duration delay);

Future<void> _twitterRealDelay(Duration delay) => Future.delayed(delay);

/// Minimum pause between attempts against different Nitter
/// instances. Failover must not turn one rate-limited instance
/// into a burst against every other instance.
const Duration twitterNitterFailoverDelay = Duration(milliseconds: 250);

/// Pause before the single FxTwitter retry. The proxy is known to
/// flap 404-then-200 on identical reads, so the retry is short but
/// not immediate.
const Duration twitterFxRetryDelay = Duration(milliseconds: 750);

/// Longest `Retry-After` wait the app will sit through before
/// moving to another instance/retrying FxTwitter. A longer value
/// still means the failed host is not retried in this operation.
const Duration twitterMaxRetryAfterDelay = Duration(seconds: 5);

/// The ordered Nitter instances one search/list read may try:
/// the configured instance first when it can search (or is a
/// custom instance of unknown capability), then the
/// search-capable set. Profile-only and down instances are
/// excluded entirely — their answer is neither a failure nor an
/// empty result for search.
List<String> twitterNitterFailoverInstances(String configuredInstance) {
  final String configured = normalizeTwitterNitterInstance(configuredInstance);
  final bool knownNonSearch =
      twitterNitterProfileOnlyInstances.contains(configured) ||
      twitterNitterDownInstances.contains(configured);
  return [
    if (!knownNonSearch) configured,
    ...twitterNitterSearchInstances.where((instance) => instance != configured),
  ];
}

/// Parses a `Retry-After` header (delta-seconds or HTTP date).
/// Returns `null` when absent/unparseable and never returns a
/// negative duration.
Duration? twitterRetryAfterDelay(Headers? headers, {DateTime? now}) {
  final String? value = headers?.value(HttpHeaders.retryAfterHeader)?.trim();
  if (value == null || value.isEmpty) return null;
  final int? seconds = int.tryParse(value);
  if (seconds != null) {
    return seconds <= 0 ? Duration.zero : Duration(seconds: seconds);
  }
  try {
    final DateTime retryAt = HttpDate.parse(value);
    final Duration delay = retryAt.difference(now ?? DateTime.now());
    return delay.isNegative ? Duration.zero : delay;
  } on Object {
    return null;
  }
}

Duration _twitterAttemptDelay(Duration minimum, DioException? error) {
  Duration delay = minimum;
  final Duration? retryAfter = twitterRetryAfterDelay(error?.response?.headers);
  if (retryAfter != null && retryAfter > delay) delay = retryAfter;
  if (delay > twitterMaxRetryAfterDelay) delay = twitterMaxRetryAfterDelay;
  return delay;
}

bool _twitterNitterShouldFailOver(DioException error) {
  if (CancelToken.isCancel(error)) return false;
  final int? status = error.response?.statusCode;
  if (status != null) {
    return status == HttpStatus.forbidden ||
        status == HttpStatus.requestTimeout ||
        status == HttpStatus.tooManyRequests ||
        status >= 500;
  }
  return switch (error.type) {
    DioExceptionType.connectionTimeout ||
    DioExceptionType.sendTimeout ||
    DioExceptionType.receiveTimeout ||
    DioExceptionType.connectionError ||
    DioExceptionType.unknown => true,
    _ => false,
  };
}

/// Every Nitter instance tried by one read failed.
class TwitterNitterFailoverException implements Exception {
  TwitterNitterFailoverException(this.attempts);

  /// One entry per attempted instance, in attempt order. The error
  /// is the transport/parse failure that made failover move on.
  final List<({String instance, Object error})> attempts;

  String get message {
    final String reasons = attempts
        .map((attempt) {
          final Object error = attempt.error;
          final String reason = switch (error) {
            DioException(:final response?) => 'HTTP ${response.statusCode}',
            DioException() => error.type.name,
            FormatException(:final message)
                when message.contains('challenge') =>
              'bot challenge',
            FormatException() => 'unparseable page',
            _ => error.runtimeType.toString(),
          };
          return '${Uri.parse(attempt.instance).host}: $reason';
        })
        .join(', ');
    return 'None of the Nitter instances answered. '
        'Tried ${attempts.length} instance'
        '${attempts.length == 1 ? '' : 's'} ($reasons). '
        'Try again later, or change the configured instance in '
        'this source settings.';
  }

  /// Instances that answered with a bot challenge, in attempt
  /// order: the visible WebView resolver targets the first.
  List<String> get challengedInstances => [
    for (final attempt in attempts)
      if (attempt.error is FormatException &&
          (attempt.error as FormatException).message.contains('challenge'))
        attempt.instance,
  ];

  @override
  String toString() => message;
}

/// Fetches one Nitter HTML page with automatic failover and parses
/// it with [parse]. The parser receives the responding instance so
/// relative media URLs resolve against the instance that actually
/// answered, while the caller keeps that page's cursor for the
/// next page.
///
/// Failover happens on 403/challenge, 408, 429, 5xx, timeouts,
/// connection failures and pages [parse] rejects as unparseable
/// ([FormatException]/[UnsupportedError]). Other HTTP statuses
/// (for example a deleted list's 404) are definitive for this
/// read and are rethrown immediately. Each instance is tried at
/// most once, with pacing and `Retry-After` honored up to
/// [twitterMaxRetryAfterDelay] between attempts.
Future<({T value, String instance})> fetchTwitterNitter<T>({
  required Dio dio,
  required String configuredInstance,
  required String path,
  Map<String, dynamic>? queryParameters,
  CancelToken? cancelToken,
  required T Function(String html, String instance) parse,
  List<String>? instances,
  TwitterRetryDelay delay = _twitterRealDelay,
}) async {
  final List<String> candidates =
      instances ?? twitterNitterFailoverInstances(configuredInstance);
  final List<({String instance, Object error})> attempts = [];

  for (int index = 0; index < candidates.length; index++) {
    final String instance = candidates[index];
    try {
      Future<Response> getPage() => dio.get(
        '$instance$path',
        queryParameters: queryParameters,
        options: Options(
          responseType: ResponseType.plain,
          headers: {
            if (twitterNitterCookieHeader(instance) != null)
              HttpHeaders.cookieHeader: twitterNitterCookieHeader(instance),
          },
        ),
        cancelToken: cancelToken,
      );
      Response response = await getPage();
      twitterRememberNitterSetCookies(
        Uri.parse(instance).host,
        response.headers[HttpHeaders.setCookieHeader],
      );
      String html = response.data as String? ?? '';
      if (isNitterChallengeHtml(html)) {
        // Click-to-continue challenges (nitter.click) are a plain
        // link: follow it once, keep the cookie it sets, and
        // retry the read. Human captchas / Anubis have no such
        // link and fall through to failover + the WebView
        // resolver — they are never automated.
        final String? continueUrl = nitterContinueUrl(html, instance);
        if (continueUrl != null) {
          final Response continued = await dio.get(
            continueUrl,
            options: Options(
              responseType: ResponseType.plain,
              headers: {
                if (twitterNitterCookieHeader(instance) != null)
                  HttpHeaders.cookieHeader: twitterNitterCookieHeader(instance),
                HttpHeaders.refererHeader: '$instance$path',
              },
            ),
            cancelToken: cancelToken,
          );
          twitterRememberNitterSetCookies(
            Uri.parse(instance).host,
            continued.headers[HttpHeaders.setCookieHeader],
          );
          response = await getPage();
          twitterRememberNitterSetCookies(
            Uri.parse(instance).host,
            response.headers[HttpHeaders.setCookieHeader],
          );
          html = response.data as String? ?? '';
        }
      }
      if (isNitterChallengeHtml(html)) {
        throw FormatException('Nitter challenge page on $instance');
      }
      return (value: parse(html, instance), instance: instance);
    } on DioException catch (error) {
      if (!_twitterNitterShouldFailOver(error)) rethrow;
      attempts.add((instance: instance, error: error));
      if (index + 1 < candidates.length) {
        await delay(_twitterAttemptDelay(twitterNitterFailoverDelay, error));
      }
    } on FormatException catch (error) {
      attempts.add((instance: instance, error: error));
      if (index + 1 < candidates.length) {
        await delay(twitterNitterFailoverDelay);
      }
    }
  }
  throw TwitterNitterFailoverException(attempts);
}

/// Whether an FxTwitter failure is worth the single retry: the
/// documented 404 flap, rate limiting, server errors and transport
/// failures. Other 4xx answers are definitive for the request.
bool twitterFxShouldRetry(DioException error) {
  if (CancelToken.isCancel(error)) return false;
  final int? status = error.response?.statusCode;
  if (status != null) {
    return status == HttpStatus.notFound ||
        status == HttpStatus.requestTimeout ||
        status == HttpStatus.tooManyRequests ||
        status >= 500;
  }
  return switch (error.type) {
    DioExceptionType.connectionTimeout ||
    DioExceptionType.sendTimeout ||
    DioExceptionType.receiveTimeout ||
    DioExceptionType.connectionError ||
    DioExceptionType.unknown => true,
    _ => false,
  };
}

/// GETs one FxTwitter URL, retrying once after a transient failure
/// or the proxy's known 404 flap. A second failure is rethrown so
/// callers can distinguish a deleted/protected tweet or account.
Future<Response<dynamic>> fxTwitterGet(
  Dio dio,
  String url, {
  Map<String, dynamic>? queryParameters,
  CancelToken? cancelToken,
  TwitterRetryDelay delay = _twitterRealDelay,
}) async {
  try {
    return await dio.get(
      url,
      queryParameters: queryParameters,
      cancelToken: cancelToken,
    );
  } on DioException catch (error) {
    if (!twitterFxShouldRetry(error)) rethrow;
    await delay(_twitterAttemptDelay(twitterFxRetryDelay, error));
    return dio.get(
      url,
      queryParameters: queryParameters,
      cancelToken: cancelToken,
    );
  }
}

/// A parsed Twitter link: a status or a profile.
typedef TwitterLink = ({String kind, int? statusId, String? handle});

/// Parses a Twitter/X link into a status id or a profile handle, or
/// `null` when the link is not a Twitter status/profile link.
///
/// Hosts: x.com, twitter.com (incl. mobile.), fxtwitter.com,
/// vxtwitter.com, fixupx.com. Paths: `/<user>/status/<id>` (also
/// `/i/status/<id>`), `/<user>`. Query strings and fragments are
/// ignored.
TwitterLink? parseTwitterLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return null;
  if (!twitterLinkHosts.contains(_normalizedHostName(uri.host))) {
    return null;
  }
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.isEmpty) return null;
  // `/i/status/<id>` (the share URL form; `/i/status` alone has
  // no id — the length check below would read past the end).
  if (segments.length == 2 && segments[0] == 'i' && segments[1] == 'status') {
    return null;
  }
  if (segments.length >= 3 && segments[0] == 'i' && segments[1] == 'status') {
    final int? id = int.tryParse(segments[2]);
    if (id == null) return null;
    return (kind: 'status', statusId: id, handle: null);
  }
  // `/<user>/status/<id>` (extra segments, e.g. `/photo/1`, are
  // ignored — the id is what matters).
  if (segments.length >= 3 && segments[1] == 'status') {
    final int? id = int.tryParse(segments[2]);
    if (id == null) return null;
    return (kind: 'status', statusId: id, handle: segments[0]);
  }
  if (segments.length == 1) {
    // A bare username — but not the site's own sections.
    const Set<String> reserved = {
      'home',
      'explore',
      'notifications',
      'messages',
      'search',
      'settings',
      'i',
      'intent',
      'hashtag',
    };
    if (reserved.contains(segments[0].toLowerCase())) return null;
    return (kind: 'profile', statusId: null, handle: segments[0]);
  }
  return null;
}

/// The canonical x.com URL of a status.
String twitterStatusUrl(String handle, int id) =>
    'https://x.com/$handle/status/$id';

/// The canonical x.com URL of a profile.
String twitterProfileUrl(String handle) => 'https://x.com/$handle';

/// A translated Twitter search: the Nitter `q` value and the `f`
/// tab (`tweets` = Latest, `top` = Top).
typedef TwitterSearchQuery = ({String q, String f});

/// Translates an e621-style tag query into a Nitter search.
///
/// Nitter passes `q` to X's search, so X's operators apply:
///
/// - `user:<handle>` -> `from:<handle>` (the author scope).
/// - `order:score`/`order:favcount`/`order:rank` -> the Top tab
///   (`f=top`); any other `order:` -> Latest (`f=tweets`).
/// - A leading `-` stays a `-` (X's exclusion).
/// - Leading `~` tokens become an OR group: `~a ~b` -> `(a OR b)`,
///   kept together with parentheses so `cat ~a ~b` means
///   `cat (a OR b)` and not `(cat a) OR b`.
/// - Any other `name:value` metatag (`rating:`, `score:`, `id:`,
///   `pool:`, `fav:`, ...) is dropped: it matches nothing on X,
///   and leaving it in `q` would empty the search.
/// - Anything else (words, `#hashtags`, `@mentions`, quoted
///   phrases) passes through as free text.
///
/// Throws [UnsupportedError] when the translated query is longer
/// than Nitter's 500-character limit.
TwitterSearchQuery twitterSearchQuery(String tags) {
  String f = 'tweets';
  final List<String> terms = [];
  final List<String> orTerms = [];
  for (final String token in tags.split(RegExp(r'\s+'))) {
    if (token.isEmpty) continue;
    String body = token;
    bool negated = false;
    bool orred = false;
    if (body.startsWith('-')) {
      negated = true;
      body = body.substring(1);
    } else if (body.startsWith('~')) {
      orred = true;
      body = body.substring(1);
    }
    if (body.isEmpty) continue;
    if (body.startsWith('user:')) {
      final String handle = body.substring('user:'.length);
      if (handle.isNotEmpty) {
        terms.add('${negated ? '-' : ''}from:$handle');
      }
      continue;
    }
    if (body.startsWith('order:')) {
      switch (body.substring('order:'.length)) {
        case 'score':
        case 'favcount':
        case 'rank':
          f = 'top';
      }
      continue;
    }
    if (body.contains(':')) continue;
    final String term = negated ? '-$body' : body;
    if (orred) {
      orTerms.add(term);
    } else {
      terms.add(term);
    }
  }
  if (orTerms.isNotEmpty) {
    terms.add('(${orTerms.join(' OR ')})');
  }
  final String q = terms.join(' ');
  if (q.length > 500) {
    throw UnsupportedError(
      'That search is too long for Nitter (over 500 characters). '
      'Shorten it and try again.',
    );
  }
  return (q: q, f: f);
}
