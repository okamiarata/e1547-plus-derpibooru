import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:mime/mime.dart';

/// Downloads through the identity's [Dio], so media requests
/// carry the same user agent and session as page requests.
///
/// Two guards keep a grid burst from turning into black tiles:
/// at most [maxConcurrentPerHost] downloads per host run at
/// once (a favorites page fires dozens of thumb requests in
/// one frame, and CDNs answer that burst with 403/429), and a
/// transient answer (403/408/429/5xx, or a connection/timeout
/// error) is retried with backoff before the cache ever sees
/// the failure. A 404/304 is reported as-is: the cache reads
/// the status itself, and evicts on 404.
class DioFileService extends FileService {
  DioFileService(
    this.dio, {
    this.receiveTimeout = const Duration(seconds: 30),
    this.maxConcurrentPerHost = 8,
    this.maxRetries = 2,
    this.retryDelay = const Duration(milliseconds: 700),
  });

  final Dio dio;

  final Duration receiveTimeout;
  final int maxConcurrentPerHost;
  final int maxRetries;
  final Duration retryDelay;

  /// Slots are shared across service instances: the file cache
  /// is rebuilt per identity, but the CDN burst limit is not.
  static final Map<String, _HostSlots> _slots = {};

  static bool _htmlForImage(String url, Response<ResponseBody> response) {
    final String path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    final bool imageUrl = const [
      '.jpg',
      '.jpeg',
      '.png',
      '.webp',
      '.gif',
      '.avif',
      '.bmp',
    ].any(path.endsWith);
    if (!imageUrl) return false;
    final String type =
        response.headers.value(HttpHeaders.contentTypeHeader)?.toLowerCase() ??
        '';
    return type.startsWith('text/html') || type.startsWith('application/xhtml');
  }

  /// §658: the identity Dio carries API Basic auth / session
  /// cookies for e621/e926/blep; those must not ride to the
  /// static CDN (a different host that only wants Referer +
  /// browser UA). Clone without them instead of sending
  /// empty Authorization/Cookie headers.
  /// §901 (Okami 2026-12-21 23:11 CST): same for the
  /// Newgrounds media CDNs (art/picon/aicon.ngfiles.com,
  /// ungrounded.net). Signed in, every art/movie/music
  /// thumb was a warning tile while games painted: games
  /// are web content and their cover loads direct
  /// (PostAudioCover, no cookie), the rest paint through
  /// this cache with the identity Dio — whose base Cookie
  /// header carried the newgrounds.com website session
  /// (clearance included) to ngfiles, a host the browser
  /// never sends it to (HAR image requests carry no
  /// Cookie at all) and which answers that shape with a
  /// challenge instead of the webp. The CDN only wants
  /// Referer + browser UA (§816), like e621 static.
  Dio _dioFor(String url) {
    final String host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    final bool sessionFreeCdn =
        RegExp(r'^static\d+\.(e621|e926)\.net$').hasMatch(host) ||
        host == 'ngfiles.com' ||
        host.endsWith('.ngfiles.com') ||
        host == 'ungrounded.net' ||
        host.endsWith('.ungrounded.net');
    if (!sessionFreeCdn) {
      return dio;
    }
    final Map<String, dynamic> headers = Map.of(dio.options.headers)
      ..remove(HttpHeaders.authorizationHeader)
      ..remove(HttpHeaders.cookieHeader);
    return dio.clone(options: dio.options.copyWith(headers: headers));
  }

  static bool _transientStatus(int status) =>
      status == 403 ||
      status == 408 ||
      status == 429 ||
      (status >= 500 && status < 600);

  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    final String host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    final _HostSlots slots = _slots.putIfAbsent(
      host,
      () => _HostSlots(maxConcurrentPerHost),
    );
    slots.limit = maxConcurrentPerHost;
    await slots.acquire();
    try {
      for (int attempt = 0; ; attempt++) {
        try {
          final Response<ResponseBody> response = await _dioFor(url)
              .get<ResponseBody>(
                url,
                options: Options(
                  responseType: ResponseType.stream,
                  headers: headers,
                  receiveTimeout: receiveTimeout,
                  validateStatus: (status) => true,
                ),
              );
          final int status = response.statusCode ?? 0;
          // §658: a CDN challenge/error page can answer 200
          // text/html for a .jpg/.webp thumb; caching that
          // HTML poisons the tile (decode fails forever).
          // Treat it as transient and never hand it to the
          // cache as an image.
          final bool htmlForImage =
              status == 200 && _htmlForImage(url, response);
          if ((_transientStatus(status) || htmlForImage) &&
              attempt < maxRetries) {
            // Drain so the connection is reusable, then retry.
            await response.data?.stream.drain<void>().catchError((_) {});
            await Future<void>.delayed(retryDelay * (attempt + 1));
            continue;
          }
          if (htmlForImage) {
            await response.data?.stream.drain<void>().catchError((_) {});
            throw HttpExceptionWithStatus(
              403,
              'CDN returned an HTML page for an image URL',
              uri: Uri.tryParse(url),
            );
          }
          if (status != 200) {
            // The cache never reads a non-200 body (304 keeps
            // the file, 404 evicts it); drain it here so the
            // connection is reusable.
            await response.data?.stream.drain<void>().catchError((_) {});
          }
          return DioFileServiceResponse(response);
        } on DioException catch (error) {
          final bool transient =
              error.type == DioExceptionType.connectionTimeout ||
              error.type == DioExceptionType.receiveTimeout ||
              error.type == DioExceptionType.sendTimeout ||
              error.type == DioExceptionType.connectionError;
          if (!transient || attempt >= maxRetries) rethrow;
          await Future<void>.delayed(retryDelay * (attempt + 1));
        }
      }
    } finally {
      // The slot caps request starts, which is where a CDN
      // decides to 429 a burst. Holding it until the body is
      // read would deadlock a caller that collects responses
      // before reading them.
      slots.release();
    }
  }
}

/// A counting semaphore for one host's downloads.
class _HostSlots {
  _HostSlots(this.limit);

  int limit;
  int _running = 0;
  final List<Completer<void>> _waiting = [];

  Future<void> acquire() {
    if (_running < limit) {
      _running++;
      return Future<void>.value();
    }
    final Completer<void> waiter = Completer<void>();
    _waiting.add(waiter);
    return waiter.future;
  }

  void release() {
    if (_waiting.isNotEmpty) {
      // Hand the slot straight to the next waiter.
      _waiting.removeAt(0).complete();
    } else if (_running > 0) {
      _running--;
    }
  }
}

class DioFileServiceResponse implements FileServiceResponse {
  DioFileServiceResponse(this.response);

  final Response<ResponseBody> response;

  final DateTime _received = DateTime.now();

  String? _header(String name) => response.headers.value(name);

  @override
  Stream<List<int>> get content =>
      response.data?.stream ?? const Stream.empty();

  @override
  int? get contentLength {
    if (int.tryParse(_header(HttpHeaders.contentLengthHeader) ?? '')
        case final int length) {
      return length;
    }
    if (response.data?.contentLength case final int length when length >= 0) {
      return length;
    }
    return null;
  }

  @override
  int get statusCode => response.statusCode ?? 0;

  @override
  String? get eTag => _header(HttpHeaders.etagHeader);

  @override
  DateTime get validTill {
    Duration age = const Duration(days: 7);
    if (_header(HttpHeaders.cacheControlHeader) case final String control) {
      for (final setting in control.split(',')) {
        final String sanitized = setting.trim().toLowerCase();
        if (sanitized == 'no-cache') {
          age = Duration.zero;
        }
        if (sanitized.startsWith('max-age=')) {
          final int seconds = int.tryParse(sanitized.split('=')[1]) ?? 0;
          if (seconds > 0) {
            age = Duration(seconds: seconds);
          }
        }
      }
    }
    return _received.add(age);
  }

  @override
  String get fileExtension {
    if (_header(HttpHeaders.contentTypeHeader) case final String type) {
      if (extensionFromMime(ContentType.parse(type).mimeType)
          case final String extension) {
        return '.$extension';
      }
    }
    return '';
  }
}
