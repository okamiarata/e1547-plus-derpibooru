import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:native_dio_adapter/native_dio_adapter.dart';

/// Create a default [Dio] instance for the given [Identity].
///
/// [onHeadersChanged] is called with the identity's full new headers
/// map when a response rotates the stored Philomena website session
/// cookies (see [refreshPhilomenaSessionCookies]); the caller persists
/// it (updating the identity), which rebuilds the client with the new
/// headers. It is only used for Philomena hosts and may be null, in
/// which case rotated cookies are still applied to this Dio instance
/// in memory, but are lost on restart.
Dio createDefaultDio(
  Identity identity, {
  CachedQuery? queryCache,
  void Function(Map<String, String> headers)? onHeadersChanged,
}) {
  final Map<String, String> headers = Map.of(identity.headers ?? {});
  // A Philomena API key is stored in the identity's headers map, but it
  // must not be sent as an HTTP header: Philomena only reads the `key`
  // query parameter, and a header would leak the key into logs. The key
  // travels only as `?key=...`, added by the Philomena client code, and
  // the log interceptor redacts it there. The captured browser user
  // agent is stored the same way: it is used as the request user
  // agent below, never sent as a header of its own. The Twitter
  // Nitter instance is stored the same way again: it is per-identity
  // config the search code reads back, never a header.
  headers.remove(philomenaApiKeyHeader);
  headers.remove(philomenaBrowserUserAgentHeader);
  headers.remove(twitterNitterInstanceHeader);
  final dio = Dio(
    BaseOptions(
      baseUrl: normalizeHostUrl(identity.host),
      headers: {
        // Philomena and FurAffinity hosts use the browser user agent
        // captured from the WebView when a website session exists:
        // Anubis denies the app's agent on Derpibooru's HTML pages
        // outright, and Cloudflare binds its clearance to the agent
        // it was solved under on FurAffinity. Other hosts keep the
        // app's agent, which identifies the app.
        HttpHeaders.userAgentHeader:
            isPhilomenaHost(identity.host) || isFurAffinityHost(identity.host)
            ? philomenaBrowserUserAgent(identity.headers) ??
                  AppInfo.instance.userAgent
            : AppInfo.instance.userAgent,
        ...headers,
      },
      sendTimeout: const Duration(seconds: 30),
      connectTimeout: const Duration(seconds: 30),
      // Without a receive timeout Dio waits forever for a response
      // that never arrives: a search that connects and then stalls
      // (a few of them do when the Pools page fires its burst of
      // ~100 date lookups) never errors, so the retry loops never
      // run and the tile stays black until it is rebuilt — the pool
      // covers loaded only after opening a pool and coming back.
      receiveTimeout: const Duration(seconds: 30),
    ),
  );
  // Philomena and FurAffinity hosts use dart:io's adapter instead
  // of Cronet (NativeAdapter): Cronet regenerates the Cookie header
  // from its own cookie store, which for Derpibooru only ever learned
  // the anonymous `_philomena_key` mints the JSON API hands out on
  // every search, so the captured website session and Anubis cookies
  // never reached the server and every CSRF fetch came back as a bot
  // challenge page (HTTP 200, no csrf meta) even right after a fresh
  // reconnect. dart:io has no automatic cookie handling and sends
  // the stored Cookie header verbatim. Other hosts keep Cronet.
  if (isPhilomenaHost(identity.host) || isFurAffinityHost(identity.host)) {
    dio.httpClientAdapter = IOHttpClientAdapter();
  } else {
    dio.httpClientAdapter = NativeAdapter();
  }
  dio.interceptors.add(NewlineReplaceInterceptor());
  dio.interceptors.add(LoggingDioInterceptor());
  if (isPhilomenaHost(identity.host)) {
    // Philomena's search API is limited to 20 requests per 10 seconds:
    // pace every search request to one per 500 ms (see
    // [philomenaSearchSlot]) so a burst of lookups can never trip it.
    // Non-search requests (single images, tag show) are not limited
    // and go through unpaced.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          if (options.path.startsWith('/api/v1/json/search')) {
            await philomenaSearchSlot();
          }
          handler.next(options);
        },
      ),
    );
    // Philomena rotates the website session token when it is older
    // than 7 days and sends the new one back as Set-Cookie on a
    // browser-pipeline response; fold it into the stored Cookie
    // header, or the session captured once would stop working after
    // the first rotation. API responses are excluded: the API hands
    // out a fresh anonymous `_philomena_key` on every search, even
    // an anonymous one, and persisting it rebuilt the whole client
    // on every search (visible as the home grid flickering with
    // framework errors right after login).
    dio.interceptors.add(
      InterceptorsWrapper(
        onResponse: (response, handler) {
          if (response.requestOptions.path.startsWith('/api/v1/json')) {
            handler.next(response);
            return;
          }
          final String? refreshed = refreshPhilomenaSessionCookies(
            dio.options.headers[HttpHeaders.cookieHeader] as String?,
            response.headers[HttpHeaders.setCookieHeader],
          );
          if (refreshed != null) {
            dio.options.headers[HttpHeaders.cookieHeader] = refreshed;
            final Map<String, String> persisted = Map.of(
              identity.headers ?? {},
            );
            persisted[HttpHeaders.cookieHeader] = refreshed;
            onHeadersChanged?.call(persisted);
          }
          handler.next(response);
        },
      ),
    );
  }
  if (isFurAffinityHost(identity.host)) {
    // FurAffinity's robots.txt sets Crawl-delay: 1: pace every
    // request to the site itself to one per second (see
    // [furAffinityRequestSlot]). Image downloads from the `t.`/`d.`/
    // `a.` CDN hosts and streamed file fetches are not page crawls
    // and go through unpaced, or the grid would load one thumb per
    // second.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          if (isFurAffinityHost(options.uri.host) &&
              options.responseType != ResponseType.stream) {
            await furAffinityRequestSlot();
          }
          handler.next(options);
        },
      ),
    );
  }
  if (queryCache != null) {
    dio.queryCache = queryCache;
  }
  dio.queryIdentity = identity.id;
  return dio;
}
