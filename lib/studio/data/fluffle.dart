import 'dart:typed_data';

import 'package:dio/dio.dart';

/// Fluffle reverse image search (§208, Okami 2026-12-13):
/// https://fluffle.xyz/ , API docs
/// https://fluffle.readme.io/reference/search-api-introduction
/// and OpenAPI https://api.fluffle.xyz/openapi/v1.json
/// (checked 2026-12-13). Public API, no key or account: one
/// endpoint, `POST /exact-search-by-file` (multipart `File`,
/// optional `Limit`), 4 MiB per request, a custom
/// identifiable User-Agent is required, one concurrent
/// request per client with a queue (429 past it). There is
/// no search-by-URL endpoint, so a URL is downloaded on the
/// device (size-capped) and uploaded as a file.
class FluffleResult {
  const FluffleResult({
    required this.id,
    required this.platform,
    required this.url,
    this.thumbnailUrl,
    this.authors = const [],
    this.match,
    this.distance,
    this.isSfw = true,
  });

  final String id;

  /// e621, Fur Affinity, Twitter, DeviantArt, etc.
  final String platform;

  /// Link to the post/submission where the image lives.
  final String url;
  final String? thumbnailUrl;
  final List<String> authors;

  /// exact / probable / unlikely.
  final String? match;

  /// 0..1, only meaningful relative to the other results.
  final double? distance;
  final bool isSfw;

  bool get nsfw => !isSfw;

  static FluffleResult? fromJson(Object? json) {
    if (json is! Map) return null;
    final Object? platform = json['platform'];
    final Object? url = json['url'];
    if (platform is! String || url is! String || url.isEmpty) return null;
    final Object? thumbnail = json['thumbnail'];
    final Object? authors = json['authors'];
    return FluffleResult(
      id: '${json['id'] ?? ''}',
      platform: platform,
      url: url,
      thumbnailUrl: thumbnail is Map && thumbnail['url'] is String
          ? thumbnail['url'] as String
          : null,
      authors: authors is List
          ? authors
                .whereType<Map<dynamic, dynamic>>()
                .map((author) => author['name'])
                .whereType<String>()
                .toList()
          : const [],
      match: json['match'] is String ? json['match'] as String : null,
      distance: json['distance'] is num
          ? (json['distance'] as num).toDouble()
          : null,
      isSfw: json['isSfw'] != false,
    );
  }
}

class FluffleException implements Exception {
  const FluffleException(this.message);
  final String message;
  @override
  String toString() => message;
}

class FluffleClient {
  FluffleClient({Dio? dio, Dio? downloadDio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: 'https://api.fluffle.xyz',
              connectTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(seconds: 90),
            ),
          ),
      _downloadDio =
          downloadDio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(seconds: 60),
            ),
          );

  final Dio _dio;
  final Dio _downloadDio;

  /// Documented per-request file limit.
  static const int maxBytes = 4 * 1024 * 1024;

  Options get _options => Options(
    headers: const {
      // Required by the Fluffle API: identify the app.
      'User-Agent': 'FluffyHoof/main (by okamiarata on GitHub)',
    },
    validateStatus: (_) => true,
    responseType: ResponseType.json,
  );

  Future<List<FluffleResult>> searchByImage(
    Uint8List bytes, {
    required String filename,
    int limit = 32,
  }) async {
    if (bytes.length > maxBytes) {
      throw const FluffleException(
        'That image is over Fluffle\'s 4 MiB limit. '
        'Shrink it and try again.',
      );
    }
    final Response<Object?> response = await _dio.post<Object?>(
      '/exact-search-by-file',
      data: FormData.fromMap({
        'File': MultipartFile.fromBytes(bytes, filename: filename),
        'Limit': limit,
      }),
      options: _options,
    );
    return _results(response);
  }

  /// No URL endpoint exists: download the image on-device
  /// (http(s) only, capped at the 4 MiB API limit) and
  /// search by file.
  Future<List<FluffleResult>> searchByUrl(String imageUrl) async {
    final Uri? uri = Uri.tryParse(imageUrl.trim());
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw const FluffleException('Paste an http(s) image URL first.');
    }
    final Response<List<int>> download = await _downloadDio.get<List<int>>(
      uri.toString(),
      options: Options(
        responseType: ResponseType.bytes,
        validateStatus: (_) => true,
      ),
    );
    final List<int>? bytes = download.data;
    if (download.statusCode != 200 || bytes == null || bytes.isEmpty) {
      throw FluffleException(
        'Could not download that image (${download.statusCode ?? 0}). '
        'Check the URL or search by file.',
      );
    }
    if (bytes.length > maxBytes) {
      throw const FluffleException(
        'That image is over Fluffle\'s 4 MiB limit. '
        'Shrink it and search by file.',
      );
    }
    final String filename = uri.pathSegments.isEmpty
        ? 'image.jpg'
        : uri.pathSegments.last;
    return searchByImage(
      Uint8List.fromList(bytes),
      filename: filename.isEmpty ? 'image.jpg' : filename,
    );
  }

  List<FluffleResult> _results(Response<Object?> response) {
    final int status = response.statusCode ?? 0;
    if (status != 200) {
      final String? detail = _errorDetail(response.data);
      throw FluffleException(switch (status) {
        429 =>
          'Fluffle is busy (429): one search at a time per '
              'client. Wait and try again.',
        413 =>
          'That image is over Fluffle\'s 4 MiB limit. '
              'Shrink it and try again.',
        415 => 'Fluffle does not support that image format (415).',
        422 =>
          'Fluffle could not process that image (422)'
              '${detail == null ? '' : ': $detail'}.',
        _ =>
          'Fluffle could not search that image ($status)'
              '${detail == null ? '' : ': $detail'}.',
      });
    }
    final Object? data = response.data;
    if (data is! Map || data['results'] is! List) {
      throw const FluffleException(
        'Fluffle answered with an unexpected format.',
      );
    }
    final List<FluffleResult> results = (data['results'] as List)
        .map(FluffleResult.fromJson)
        .whereType<FluffleResult>()
        .toList();
    return sortFluffleResults(results);
  }

  String? _errorDetail(Object? data) {
    if (data is! Map || data['errors'] is! List) return null;
    final List<String> messages = (data['errors'] as List)
        .whereType<Map<dynamic, dynamic>>()
        .map((error) => error['message'])
        .whereType<String>()
        .toList();
    return messages.isEmpty ? null : messages.join('; ');
  }
}

/// §239: exact matches first, then probable, then unlikely
/// (unknown labels between probable and unlikely); distance
/// only orders inside the same match kind — an unlikely
/// result with a small distance must not jump ahead of an
/// exact/probable one.
List<FluffleResult> sortFluffleResults(List<FluffleResult> results) {
  int rank(String? match) => switch (match?.toLowerCase()) {
    'exact' => 0,
    'probable' => 1,
    'unlikely' => 3,
    _ => 2,
  };
  final List<FluffleResult> sorted = [...results];
  sorted.sort((a, b) {
    final int byMatch = rank(a.match).compareTo(rank(b.match));
    if (byMatch != 0) return byMatch;
    return (a.distance ?? 2).compareTo(b.distance ?? 2);
  });
  return sorted;
}
