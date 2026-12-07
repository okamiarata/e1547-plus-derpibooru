import 'package:dio/dio.dart';
import 'package:e1547/shared/shared.dart';

/// A FurryAPI request that failed, with the exact failure in
/// [message] (the HTTP status and body, or the transport
/// error) so the page shows what really happened.
class FurryIstException implements Exception {
  const FurryIstException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// One raw FurryAPI answer: the HTTP status and the decoded
/// body. The seam the widget/service tests fake, so no test
/// ever touches the real api.furry.ist.
typedef FurryIstFetcher =
    Future<({int statusCode, Object? data})> Function(Uri uri);

/// Fetches one random fursuit photo from FurryAPI.
///
/// Deliberately standalone: a plain [Dio] with no identity, no
/// cookies and no auth headers — the app never sends the active
/// source's session to this third-party API. One GET per photo,
/// nothing enumerated, nothing cached by the service (the
/// endpoint answers `no-store`; the photo URL itself is
/// immutably cacheable by the image cache).
class FurryIstRandomImageService {
  FurryIstRandomImageService({FurryIstFetcher? fetcher})
    : _fetcher = fetcher ?? _fetch;

  final FurryIstFetcher _fetcher;

  /// The request for one random photo in [mode] (`large`
  /// horizontal, `box` vertical — see [furryIstModeForSize]).
  static Uri randomImageUri(String mode) => Uri.parse(
    furryIstRandomImageUrl,
  ).replace(queryParameters: {'format': 'json', 'mode': mode});

  /// Asks the API for one random photo in [mode].
  ///
  /// Throws a [FurryIstException] with the exact HTTP failure,
  /// or the [FormatException] from [parseFurryIstRandomImage]
  /// when the answer is not the documented shape.
  Future<FurryIstRandomImage> randomImage(String mode) async {
    final ({int statusCode, Object? data}) answer;
    try {
      answer = await _fetcher(randomImageUri(mode));
    } on DioException catch (error) {
      throw FurryIstException(
        'FurryAPI request failed: ${error.message ?? error}',
      );
    }
    if (answer.statusCode != 200) {
      throw FurryIstException(
        'FurryAPI request failed (HTTP ${answer.statusCode}): '
        '${answer.data}',
        statusCode: answer.statusCode,
      );
    }
    return parseFurryIstRandomImage(answer.data);
  }

  static Future<({int statusCode, Object? data})> _fetch(Uri uri) async {
    final Dio dio = Dio(
      BaseOptions(
        // The exact status/body are reported by the service, so
        // Dio must not throw them away first.
        validateStatus: (_) => true,
      ),
    );
    try {
      final Response<Object?> response = await dio.getUri<Object?>(uri);
      return (statusCode: response.statusCode ?? 0, data: response.data);
    } finally {
      dio.close();
    }
  }
}
