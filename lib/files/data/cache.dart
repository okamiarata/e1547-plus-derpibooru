import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:e1547/files/files.dart';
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

class _MediaRefererInterceptor extends Interceptor {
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
