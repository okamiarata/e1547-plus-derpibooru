import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/shared/data/media_headers.dart';
import 'package:flutter_avif/flutter_avif.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:mime/mime.dart';

/// §914: transcodes AVIF bytes to PNG bytes, or returns
/// null when the bytes cannot be decoded. Injectable so
/// tests can prove the cache wiring without the native
/// libavif the plugin bundles per platform.
typedef AvifTranscoder = Future<Uint8List?> Function(Uint8List bytes);

/// §914 (Okami 2026-12-22 00:58 CST, §901 desktop:
/// «Toonkotsu muestra esto» — Home grid titles/authors
/// loaded, every cover a warning tile): the ToonKotsu
/// image host serves AVIF bytes for every cover/page,
/// behind `.jpg` URLs and whatever Accept/extension is
/// asked (verified live guest 2026-12-22: bare 403,
/// Referer+any UA 200 `image/avif` `ftypavif`, `.webp`/
/// `.png`/`?format=` variants all the same AVIF; HAR
/// toonkotsu-home cover legs are `image/avif` too).
/// Flutter's codec cannot decode AVIF (`Invalid image
/// data` on the exact cover bytes with the project
/// toolchain), so each tile downloaded fine and warned
/// at decode — the §837 limit («el host de covers
/// responde siempre AVIF… si Home carga series con
/// portadas en blanco, es la siguiente ronda») landing.
/// Transcode AVIF to PNG here, in the one transport
/// every cached surface paints through (grid, detail,
/// pools/comics, Search, Favourites, bookmarks, reader
/// pages), so the cache stores a PNG Flutter decodes.
/// A poisoned AVIF already cached is evicted by the
/// tile retry (§903) and the refetch lands transcoded.
Future<Uint8List?> transcodeAvifToPng(Uint8List bytes) async {
  final List<AvifFrameInfo> frames = await decodeAvif(bytes);
  try {
    if (frames.isEmpty) return null;
    // Animated AVIF keeps its first frame: it warned
    // entirely before, a still cover beats no cover.
    final ByteData? png = await frames.first.image.toByteData(
      format: ui.ImageByteFormat.png,
    );
    return png?.buffer.asUint8List();
  } finally {
    for (final AvifFrameInfo frame in frames) {
      frame.image.dispose();
    }
  }
}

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
    this.avifTranscoder = transcodeAvifToPng,
  });

  final Dio dio;

  final Duration receiveTimeout;
  final int maxConcurrentPerHost;
  final int maxRetries;
  final Duration retryDelay;
  final AvifTranscoder avifTranscoder;

  static final Logger _avifLogger = Logger('AvifTranscode');

  /// §914: AVIF magic — an `ftyp` box whose major brand
  /// is an AVIF brand. The extension and even the
  /// content type can lie (ToonKotsu `.jpg` URLs), the
  /// bytes do not.
  static bool isAvifBytes(List<int> bytes) {
    if (bytes.length < 12) return false;
    if (String.fromCharCodes(bytes.sublist(4, 8)) != 'ftyp') {
      return false;
    }
    return const {
      'avif',
      'avis',
      'mif1',
      'mif2',
      'msf1',
    }.contains(String.fromCharCodes(bytes.sublist(8, 12)));
  }

  /// §914: buffer-and-check only where AVIF is expected
  /// — an honest `image/avif` answer, a `.avif` URL, or
  /// the ToonKotsu image host whose covers/pages are
  /// always AVIF behind `.jpg` names. Every other image
  /// keeps streaming untouched.
  static bool shouldTranscodeAvif(String url, String? contentType) {
    if ((contentType ?? '').toLowerCase().contains('image/avif')) {
      return true;
    }
    final Uri? uri = Uri.tryParse(url);
    if (uri == null) return false;
    final String host = uri.host.toLowerCase();
    return host == 'toonkotsu.com' ||
        host.endsWith('.toonkotsu.com') ||
        uri.path.toLowerCase().endsWith('.avif');
  }

  /// §914: buffers a 200 body that may be AVIF and hands
  /// the cache PNG bytes instead. Non-AVIF bytes and a
  /// failed decode pass through as the original body —
  /// never worse than the warning tile AVIF already was.
  Future<FileServiceResponse> _maybeTranscodeAvif(
    String url, {
    required String? contentType,
    required Stream<List<int>> content,
    required int? contentLength,
    required String? eTag,
    required DateTime validTill,
    required String fileExtension,
  }) async {
    if (!shouldTranscodeAvif(url, contentType)) {
      return _BytesFileServiceResponse(
        statusCode: 200,
        content: content,
        contentLength: contentLength,
        eTag: eTag,
        validTill: validTill,
        fileExtension: fileExtension,
      );
    }
    final BytesBuilder builder = BytesBuilder(copy: false);
    await for (final List<int> chunk in content) {
      builder.add(chunk);
    }
    final Uint8List bytes = builder.takeBytes();
    FileServiceResponse original() => _BytesFileServiceResponse(
      statusCode: 200,
      content: Stream.value(bytes),
      contentLength: bytes.length,
      eTag: eTag,
      validTill: validTill,
      fileExtension: fileExtension,
    );
    if (!isAvifBytes(bytes)) return original();
    final String host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    try {
      final Uint8List? png = await avifTranscoder(bytes);
      if (png == null || png.isEmpty) {
        _avifLogger.warn('failed', {'host': host, 'bytes': bytes.length});
        return original();
      }
      _avifLogger.info('transcoded', {
        'host': host,
        'bytes_in': bytes.length,
        'bytes_out': png.length,
      });
      return _BytesFileServiceResponse(
        statusCode: 200,
        content: Stream.value(png),
        contentLength: png.length,
        eTag: eTag,
        validTill: validTill,
        fileExtension: '.png',
      );
    } on Object catch (error) {
      _avifLogger.warn('failed', {
        'host': host,
        'bytes': bytes.length,
        'error_type': error.runtimeType.toString(),
      });
      return original();
    }
  }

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
        joinedResponseHeader(
          response.headers,
          HttpHeaders.contentTypeHeader,
        )?.toLowerCase() ??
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
  /// §1238 enmienda por log (Okami 2026-12-30 16:28
  /// CST): Nyiff feed ok covers=19/22 y ninguna línea
  /// NyiffMedia pese a grid warnings. La base §1238
  /// quitó el UA de mediaHttpHeaders, pero media viaja
  /// por el Dio de identidad, cuyo UA base Nyiff es de
  /// navegador (§1188 para HTML guest): la petición
  /// seguía disfrazada. Referer-only tiene que valer
  /// en el transporte, no solo en el mapa de headers.
  /// Hermana rule34 §1233, misma forma.
  static bool isRefererOnlyMediaUrl(String url) {
    final String host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    return host == 'nyiff.net' ||
        host.endsWith('.nyiff.net') ||
        host == 'rule34.xxx' ||
        host.endsWith('.rule34.xxx');
  }

  static Map<String, String>? refererOnlyMediaHeaders(
    String url,
    Map<String, String>? headers,
  ) {
    if (!isRefererOnlyMediaUrl(url) || headers == null) return headers;
    return Map.of(headers)
      ..removeWhere(
        (name, _) => const {
          HttpHeaders.userAgentHeader,
          HttpHeaders.cookieHeader,
          HttpHeaders.authorizationHeader,
        }.contains(name.toLowerCase()),
      );
  }

  static Dio refererOnlyMediaDio(Dio dio, String url) {
    if (!isRefererOnlyMediaUrl(url)) return dio;
    final Map<String, dynamic> headers = Map.of(dio.options.headers)
      ..removeWhere(
        (name, _) => const {
          HttpHeaders.userAgentHeader,
          HttpHeaders.cookieHeader,
          HttpHeaders.authorizationHeader,
        }.contains(name.toLowerCase()),
      );
    return dio.clone(options: dio.options.copyWith(headers: headers));
  }

  static final Logger _nyiffLogger = Logger('NyiffMedia');

  /// §1238 enmienda: validateStatus acepta todo status,
  /// así un 403 final nunca pasa por onError del
  /// interceptor §1211 y el log quedaba mudo. El
  /// outcome final se nombra aquí, sin URL ni valores.
  static Map<String, Object?>? nyiffMediaOutcomeLog(
    String url, {
    required int status,
    required int attempt,
    bool htmlForImage = false,
  }) {
    final String host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    if (host != 'nyiff.net' && !host.endsWith('.nyiff.net')) return null;
    return {
      'outcome': status == 200 && !htmlForImage ? 'ok' : 'error',
      'host': host,
      'status': status,
      'attempt': attempt,
      'html_for_image': htmlForImage,
    };
  }

  Dio _dioFor(String url) {
    final String host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    final bool sessionFreeCdn =
        RegExp(r'^static\d+\.(e621|e926)\.net$').hasMatch(host) ||
        host == 'ngfiles.com' ||
        host.endsWith('.ngfiles.com') ||
        host == 'ungrounded.net' ||
        host.endsWith('.ungrounded.net');
    if (isRefererOnlyMediaUrl(url)) {
      return refererOnlyMediaDio(dio, url);
    }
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

  /// §903 (Okami 2026-12-22 00:17 CST, probando §901):
  /// «Newgrounds sigue igual». Scoping the session cookie
  /// off ngfiles (§901) did not move the device verdict:
  /// art/movie/music tiles still warn, games still paint.
  /// The CDN itself serves every thumb guest in every
  /// header shape tried from the VM (bare, Referer,
  /// browser/app/Dart UA, fake Cookie: all 200 image/webp),
  /// and the parser extracts the HAR card thumbs, so the
  /// remaining difference is the transport path itself:
  /// games paint through a direct Image.network (dart:io,
  /// media headers only, no identity Dio, no interceptors,
  /// no cache), everything else through this service on
  /// the identity Dio. Align the Newgrounds media CDNs to
  /// the proven games path: a bare dart:io client carrying
  /// only the HAR image shape (Referer + browser UA +
  /// image Accept, never Cookie/Authorization), still
  /// behind the same per-host slot limit, retry and
  /// HTML-for-image guards, and still cached. The outcome
  /// is logged (host/status/error type only, no values)
  /// so the next device verdict carries evidence either
  /// way.
  static bool isNewgroundsMediaUrl(String url) {
    final String host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    return host == 'ngfiles.com' ||
        host.endsWith('.ngfiles.com') ||
        host == 'ungrounded.net' ||
        host.endsWith('.ungrounded.net');
  }

  static final Logger _ngLogger = Logger('NewgroundsMedia');

  static HttpClient? _directClient;

  static HttpClient get _direct {
    final HttpClient client = _directClient ??= HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..autoUncompress = true;
    return client;
  }

  /// The exact headers the direct Newgrounds media request
  /// carries: the media headers the games cover sends
  /// (Referer + browser UA), the HAR image Accept, and any
  /// explicit per-image header except session material.
  static Map<String, String> newgroundsMediaHeaders(
    String url, {
    Map<String, String>? headers,
  }) {
    final Map<String, String> result = {
      ...?mediaHttpHeaders(url),
      HttpHeaders.acceptHeader:
          'image/avif,image/webp,image/apng,image/svg+xml,'
          'image/*,*/*;q=0.8',
    };
    if (headers != null) {
      for (final MapEntry<String, String> header in headers.entries) {
        final String name = header.key.toLowerCase();
        if (name == HttpHeaders.cookieHeader ||
            name == HttpHeaders.authorizationHeader) {
          continue;
        }
        result[header.key] = header.value;
      }
    }
    result.removeWhere(
      (name, _) =>
          name.toLowerCase() == HttpHeaders.cookieHeader ||
          name.toLowerCase() == HttpHeaders.authorizationHeader,
    );
    return result;
  }

  Future<FileServiceResponse> _getNewgroundsDirect(
    String url, {
    Map<String, String>? headers,
  }) async {
    final String host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    for (int attempt = 0; ; attempt++) {
      try {
        final HttpClientRequest request = await _direct.getUrl(Uri.parse(url));
        newgroundsMediaHeaders(
          url,
          headers: headers,
        ).forEach(request.headers.set);
        final HttpClientResponse response = await request.close().timeout(
          receiveTimeout,
        );
        final int status = response.statusCode;
        final String type =
            response.headers.contentType?.mimeType.toLowerCase() ?? '';
        final bool htmlForImage =
            status == 200 && _htmlForImageContentType(url, type);
        if ((_transientStatus(status) || htmlForImage) &&
            attempt < maxRetries) {
          await response.drain<void>().catchError((_) {});
          await Future<void>.delayed(retryDelay * (attempt + 1));
          continue;
        }
        _ngLogger.info('direct', {
          'host': host,
          'status': status,
          'attempt': attempt,
          'html_for_image': htmlForImage,
        });
        if (htmlForImage) {
          await response.drain<void>().catchError((_) {});
          throw HttpExceptionWithStatus(
            403,
            'CDN returned an HTML page for an image URL',
            uri: Uri.tryParse(url),
          );
        }
        if (status != 200) {
          await response.drain<void>().catchError((_) {});
          return _DirectFileServiceResponse(
            statusCode: status,
            headers: response.headers,
            content: const Stream.empty(),
            contentLength: null,
          );
        }
        final _DirectFileServiceResponse direct = _DirectFileServiceResponse(
          statusCode: status,
          headers: response.headers,
          content: response,
          contentLength: response.contentLength >= 0
              ? response.contentLength
              : null,
        );
        // §914: an AVIF answer transcodes to PNG for the
        // cache, whichever transport fetched it.
        return await _maybeTranscodeAvif(
          url,
          contentType: type,
          content: direct.content,
          contentLength: direct.contentLength,
          eTag: direct.eTag,
          validTill: direct.validTill,
          fileExtension: direct.fileExtension,
        );
      } on Object catch (error) {
        final bool transient =
            error is SocketException ||
            error is TimeoutException ||
            error is HttpException;
        if (!transient || attempt >= maxRetries) {
          _ngLogger.warn('direct_failed', {
            'host': host,
            'attempt': attempt,
            'error_type': error.runtimeType.toString(),
          });
          rethrow;
        }
        await Future<void>.delayed(retryDelay * (attempt + 1));
      }
    }
  }

  static bool _htmlForImageContentType(String url, String type) {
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
    return type.startsWith('text/html') || type.startsWith('application/xhtml');
  }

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
      // §903: Newgrounds media rides the direct dart:io
      // path the games cover proved on device, not the
      // identity Dio (see isNewgroundsMediaUrl).
      if (isNewgroundsMediaUrl(url)) {
        return await _getNewgroundsDirect(url, headers: headers);
      }
      for (int attempt = 0; ; attempt++) {
        try {
          final Response<ResponseBody> response = await _dioFor(url)
              .get<ResponseBody>(
                url,
                options: Options(
                  responseType: ResponseType.stream,
                  headers: refererOnlyMediaHeaders(url, headers),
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
            final Map<String, Object?>? log = nyiffMediaOutcomeLog(
              url,
              status: status,
              attempt: attempt,
              htmlForImage: true,
            );
            if (log != null) _nyiffLogger.warn('NyiffMedia leg', log);
            await response.data?.stream.drain<void>().catchError((_) {});
            throw HttpExceptionWithStatus(
              403,
              'CDN returned an HTML page for an image URL',
              uri: Uri.tryParse(url),
            );
          }
          if (status != 200) {
            final Map<String, Object?>? log = nyiffMediaOutcomeLog(
              url,
              status: status,
              attempt: attempt,
            );
            if (log != null) _nyiffLogger.warn('NyiffMedia leg', log);
            // The cache never reads a non-200 body (304 keeps
            // the file, 404 evicts it); drain it here so the
            // connection is reusable.
            await response.data?.stream.drain<void>().catchError((_) {});
            return DioFileServiceResponse(response);
          }
          final Map<String, Object?>? log = nyiffMediaOutcomeLog(
            url,
            status: status,
            attempt: attempt,
          );
          if (log != null) _nyiffLogger.info('NyiffMedia leg', log);
          final DioFileServiceResponse served = DioFileServiceResponse(
            response,
          );
          // §914: ToonKotsu covers/pages (and any honest
          // AVIF answer) transcode to PNG for the cache;
          // everything else streams through untouched.
          return await _maybeTranscodeAvif(
            url,
            contentType: joinedResponseHeader(
              response.headers,
              HttpHeaders.contentTypeHeader,
            ),
            content: served.content,
            contentLength: served.contentLength,
            eTag: served.eTag,
            validTill: served.validTill,
            fileExtension: served.fileExtension,
          );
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

/// §1233 enmienda por log (Okami 2026-12-30 16:14
/// CST): rule34 media answers with TWO cache-control
/// headers; Dio Headers.value throws on duplicates
/// ("cache-control header has more than one value"),
/// uncaught in the cache contract, so every
/// Kurosearch tile warned despite a good body. Join
/// duplicates instead of value() everywhere the file
/// service reads a response header.
String? joinedResponseHeader(Headers headers, String name) =>
    headers[name]?.join(',');

class DioFileServiceResponse implements FileServiceResponse {
  DioFileServiceResponse(this.response);

  final Response<ResponseBody> response;

  final DateTime _received = DateTime.now();

  String? _header(String name) => joinedResponseHeader(response.headers, name);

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

/// §903: the direct dart:io Newgrounds media response,
/// shaped for the same cache contract as
/// [DioFileServiceResponse] (status, eTag, validTill from
/// cache-control, extension from content type).
class _DirectFileServiceResponse implements FileServiceResponse {
  _DirectFileServiceResponse({
    required this.statusCode,
    required this.headers,
    required this.content,
    required this.contentLength,
  });

  @override
  final int statusCode;

  final HttpHeaders headers;

  @override
  final Stream<List<int>> content;

  @override
  final int? contentLength;

  final DateTime _received = DateTime.now();

  @override
  String? get eTag => headers[HttpHeaders.etagHeader]?.firstOrNull;

  @override
  DateTime get validTill {
    Duration age = const Duration(days: 7);
    final List<String>? controls = headers[HttpHeaders.cacheControlHeader];
    if (controls != null) {
      for (final String setting in controls.join(',').split(',')) {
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
    final ContentType? type = headers.contentType;
    if (type != null) {
      if (extensionFromMime(type.mimeType) case final String extension) {
        return '.$extension';
      }
    }
    return '';
  }
}

/// §914: a buffered 200 body shaped for the cache
/// contract — the transcoded PNG, or the original bytes
/// when they were not AVIF / could not be decoded.
class _BytesFileServiceResponse implements FileServiceResponse {
  _BytesFileServiceResponse({
    required this.statusCode,
    required this.content,
    required this.contentLength,
    required this.eTag,
    required this.validTill,
    required this.fileExtension,
  });

  @override
  final int statusCode;

  @override
  final Stream<List<int>> content;

  @override
  final int? contentLength;

  @override
  final String? eTag;

  @override
  final DateTime validTill;

  @override
  final String fileExtension;
}
