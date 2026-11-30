import 'dart:io';

import 'package:dio/dio.dart';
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
  // the log interceptor redacts it there.
  headers.remove(philomenaApiKeyHeader);
  final dio = Dio(
    BaseOptions(
      baseUrl: normalizeHostUrl(identity.host),
      headers: {
        HttpHeaders.userAgentHeader: AppInfo.instance.userAgent,
        ...headers,
      },
      sendTimeout: const Duration(seconds: 30),
      connectTimeout: const Duration(seconds: 30),
    ),
  );
  dio.httpClientAdapter = NativeAdapter();
  dio.interceptors.add(NewlineReplaceInterceptor());
  dio.interceptors.add(LoggingDioInterceptor());
  if (isPhilomenaHost(identity.host)) {
    // Philomena rotates the website session token when it is older
    // than 7 days and sends the new one back as Set-Cookie; fold it
    // into the stored Cookie header, or the session captured once
    // would stop working after the first rotation.
    dio.interceptors.add(
      InterceptorsWrapper(
        onResponse: (response, handler) {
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
  if (queryCache != null) {
    dio.queryCache = queryCache;
  }
  dio.queryIdentity = identity.id;
  return dio;
}
