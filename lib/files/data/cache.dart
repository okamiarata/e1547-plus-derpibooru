import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:e1547/files/files.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/shared/data/media_headers.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';

const String fileCacheKey = DefaultCacheManager.key;

CacheManager createFileCache({
  required Dio dio,
  required GeneratedDatabase database,
  Duration stalePeriod = const Duration(days: 7),
  int maxNrOfCacheObjects = 2000,
}) {
  // Some image CDNs (Fandom, Pixiv) reject requests without a
  // Referer. Add it at the shared cache transport so every
  // surface benefits, including old blocks that stored no
  // referer metadata. Explicit per-image headers still win.
  final bool alreadyInstalled = dio.interceptors.any(
    (interceptor) => interceptor is _MediaRefererInterceptor,
  );
  if (!alreadyInstalled) {
    dio.interceptors.add(_MediaRefererInterceptor());
  }
  return CacheManager(
    Config(
      fileCacheKey,
      stalePeriod: stalePeriod,
      maxNrOfCacheObjects: maxNrOfCacheObjects,
      repo: DriftFileCacheStorage(
        repository: FileCacheRepository(database: database),
        cache: fileCacheKey,
      ),
      fileService: DioFileService(dio),
    ),
  );
}

/// §1211 enmienda por log (Okami 2026-12-30 13:29
/// CST): el log enviado era anterior a la captura
/// Nyiff y no traía ninguna línea Nyiff, así que la
/// causa de las portadas warning quedó sin prueba en
/// log. Un fallo de media Nyiff ahora deja línea
/// propia (host/status/tipo, sin URL ni valores)
/// para que el próximo log sí distinga muro de
/// transporte de otra cosa.
bool nyiffMediaLogHost(String host) {
  final String lower = host.toLowerCase();
  return lower == 'nyiff.net' || lower.endsWith('.nyiff.net');
}

/// §1233 (Okami 2026-12-30 16:13 CST): Kurosearch
/// sesión confirmada pero grid warnings — un fallo de
/// media rule34 deja línea propia (host/status/tipo,
/// sin URL ni valores) para que el próximo log
/// distinga muro Cloudflare de otra cosa.
bool kurosearchMediaLogHost(String host) {
  final String lower = host.toLowerCase();
  return lower == 'rule34.xxx' || lower.endsWith('.rule34.xxx');
}

class _MediaRefererInterceptor extends Interceptor {
  static final Logger _nyiffLogger = Logger('NyiffMedia');
  static final Logger _kurosearchLogger = Logger('KurosearchMedia');

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final Map<String, String>? headers = mediaHttpHeaders(
      options.uri.toString(),
    );
    if (headers != null) {
      for (final MapEntry<String, String> header in headers.entries) {
        options.headers.putIfAbsent(header.key, () => header.value);
      }
    }
    handler.next(options);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final String host = err.requestOptions.uri.host;
    if (nyiffMediaLogHost(host)) {
      _nyiffLogger.warn('NyiffMedia leg', {
        'outcome': 'error',
        'host': host.toLowerCase(),
        'status': err.response?.statusCode,
        'error_type': err.type.name,
      });
    }
    if (kurosearchMediaLogHost(host)) {
      _kurosearchLogger.warn('KurosearchMedia leg', {
        'outcome': 'error',
        'host': host.toLowerCase(),
        'status': err.response?.statusCode,
        'error_type': err.type.name,
      });
    }
    handler.next(err);
  }
}

Future<void> discardLegacyFileCache() async {
  final File index = File(
    join((await getApplicationSupportDirectory()).path, '$fileCacheKey.json'),
  );
  if (!index.existsSync()) return;
  await index.delete();
  final Directory files = Directory(
    join((await getTemporaryDirectory()).path, fileCacheKey),
  );
  if (files.existsSync()) {
    await files.delete(recursive: true);
  }
}
