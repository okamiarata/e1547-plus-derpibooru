import 'dart:typed_data';

import 'package:dio/dio.dart';

/// FuzzySearch reverse image search (§207, Okami 2026-12-13):
/// https://fuzzysearch.net/ indexes FurAffinity, Weasyl, e621
/// and Twitter. Its API (https://api.fuzzysearch.net/
/// swagger-ui/, OpenAPI 0.2.8 checked 2026-12-13) requires an
/// `x-api-key` header on every search endpoint — there is no
/// guest search (a keyless probe answers 401) and no public
/// self-service key page was found, so the key is the user's
/// own, stored locally in Settings and never embedded in the
/// app. Search by image URL (`GET /v1/url`), by upload
/// (`POST /v1/image`, multipart field `image`) or by hash;
/// results carry site, submission id, image URL, artists,
/// tags, rating and hash distance.
class FuzzySearchResult {
  const FuzzySearchResult({
    required this.site,
    required this.siteId,
    required this.imageUrl,
    required this.filename,
    this.artists = const [],
    this.tags = const [],
    this.rating,
    this.distance,
    this.sources = const [],
  });

  /// FurAffinity / Weasyl / e621 / Twitter / Unknown.
  final String site;

  /// Submission id on that site, as a string.
  final String siteId;

  /// Direct image URL of the match.
  final String imageUrl;

  final String filename;
  final List<String> artists;
  final List<String> tags;

  /// general / mature / adult, when known.
  final String? rating;

  /// Perceptual-hash distance: 0 is identical.
  final int? distance;

  /// e621 source links, when present.
  final List<String> sources;

  bool get nsfw => rating == 'adult' || rating == 'mature';

  /// The submission page for this match, derived from the
  /// site + id the API returns; null for unknown sites.
  String? get submissionUrl => switch (site) {
    'FurAffinity' => 'https://www.furaffinity.net/view/$siteId/',
    'e621' => 'https://e621.net/posts/$siteId',
    'Weasyl' => 'https://www.weasyl.com/submission/$siteId',
    'Twitter' => 'https://twitter.com/i/status/$siteId',
    _ => null,
  };

  static FuzzySearchResult? fromJson(Object? json) {
    if (json is! Map) return null;
    final Object? site = json['site'];
    final Object? url = json['url'];
    if (site is! String || url is! String || url.isEmpty) return null;
    List<String> strings(Object? value) =>
        value is List ? value.whereType<String>().toList() : const [];
    final Object? siteInfo = json['site_info'];
    return FuzzySearchResult(
      site: site,
      siteId: '${json['site_id_str'] ?? json['site_id'] ?? ''}',
      imageUrl: url,
      filename: '${json['filename'] ?? ''}',
      artists: strings(json['artists']),
      tags: strings(json['tags']),
      rating: json['rating'] is String ? json['rating'] as String : null,
      distance: json['distance'] is num
          ? (json['distance'] as num).toInt()
          : null,
      sources: siteInfo is Map ? strings(siteInfo['sources']) : const [],
    );
  }
}

class FuzzySearchException implements Exception {
  const FuzzySearchException(this.message);
  final String message;
  @override
  String toString() => message;
}

class FuzzySearchClient {
  FuzzySearchClient({Dio? dio, required this.apiKey})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: 'https://api.fuzzysearch.net',
              connectTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(seconds: 60),
            ),
          );

  final Dio _dio;

  /// The user's own key; sent only to api.fuzzysearch.net.
  final String apiKey;

  Options get _options => Options(
    headers: {'x-api-key': apiKey},
    validateStatus: (_) => true,
    responseType: ResponseType.json,
  );

  Future<List<FuzzySearchResult>> searchByUrl(String imageUrl) async {
    final Response<Object?> response = await _dio.get<Object?>(
      '/v1/url',
      queryParameters: {'url': imageUrl},
      options: _options,
    );
    return _results(response);
  }

  Future<List<FuzzySearchResult>> searchByImage(
    Uint8List bytes, {
    required String filename,
  }) async {
    final Response<Object?> response = await _dio.post<Object?>(
      '/v1/image',
      data: FormData.fromMap({
        'image': MultipartFile.fromBytes(bytes, filename: filename),
      }),
      options: _options,
    );
    return _results(response);
  }

  List<FuzzySearchResult> _results(Response<Object?> response) {
    final int status = response.statusCode ?? 0;
    if (status == 401) {
      throw const FuzzySearchException(
        'FuzzySearch rejected the API key (401). Check your own '
        'key — the app ships without one.',
      );
    }
    if (status == 429) {
      throw const FuzzySearchException(
        'FuzzySearch rate limit exhausted for this API key (429). '
        'Wait and try again.',
      );
    }
    if (status == 413) {
      throw const FuzzySearchException(
        'That image is too large for FuzzySearch (413).',
      );
    }
    if (status != 200) {
      throw FuzzySearchException(
        'FuzzySearch could not search that image ($status). '
        'Check the image or URL and try again.',
      );
    }
    final Object? data = response.data;
    if (data is! List) {
      throw const FuzzySearchException(
        'FuzzySearch answered with an unexpected format.',
      );
    }
    final List<FuzzySearchResult> results = data
        .map(FuzzySearchResult.fromJson)
        .whereType<FuzzySearchResult>()
        .toList();
    results.sort(
      (a, b) => (a.distance ?? 1 << 30).compareTo(b.distance ?? 1 << 30),
    );
    return results;
  }
}
