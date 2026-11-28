import 'package:dio/dio.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';

class TagClient {
  TagClient({required this.dio});

  final Dio dio;

  // Technically missing get()
  Future<List<Tag>> page({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) => dio
      .get(
        '/tags.json',
        queryParameters: {'page': page, 'limit': limit, ...?query},
        cancelToken: cancelToken,
      )
      .then(unwrapRailsArray)
      .then((response) => response.data.map<Tag>(E621Tag.fromJson).toList());

  Future<List<TagPreview>> preview({
    required String tags,
    CancelToken? cancelToken,
  }) => dio
      .post(
        '/tags/preview.json',
        data: {'tags': tags},
        cancelToken: cancelToken,
      )
      .then(unwrapRailsArray)
      .then(
        (response) => response.data
            .map<TagPreview>(
              (json) => TagPreview.fromJson(json as Map<String, dynamic>),
            )
            .toList(),
      );

  Future<List<Tag>> autocomplete({
    String? search,
    int? limit,
    int? category,
    CancelToken? cancelToken,
  }) async {
    search ??= '';
    if (isPhilomenaHost(dio.options.baseUrl)) {
      return _autocompletePhilomena(search: search, cancelToken: cancelToken);
    }
    if (search.contains(':')) return [];
    if (category == null) {
      if (search.length < 3) return [];
      return dio
          .get(
            '/tags/autocomplete.json',
            queryParameters: {'search[name_matches]': search},
            cancelToken: cancelToken,
          )
          .then(unwrapRailsArray)
          .then(
            (response) =>
                response.data.map<Tag>(E621Tag.fromJson).take(3).toList(),
          );
    } else {
      return page(
        limit: limit,
        query: {
          'search[name_matches]': '$search*',
          'search[category]': category,
          'search[order]': 'count',
        }.toQuery(),
      );
    }
  }

  /// Philomena tag search: `GET /api/v1/json/search/tags?q=...`.
  ///
  /// Unlike the e621 path, a `:` in the search text is allowed (Philomena
  /// tag searches accept it). If the endpoint fails or the response has an
  /// unexpected shape, an empty list is returned instead of breaking the
  /// post search that triggered the autocomplete.
  Future<List<Tag>> _autocompletePhilomena({
    required String search,
    CancelToken? cancelToken,
  }) async {
    if (search.length < 3) return [];
    try {
      final Response response = await dio.get(
        '/api/v1/json/search/tags',
        queryParameters: {'q': search, 'page': 1}.toQuery(),
        cancelToken: cancelToken,
      );
      final List<dynamic> tags =
          (response.data as Map<String, dynamic>)['tags'] as List? ?? [];
      return tags.map<Tag>(PhilomenaTag.fromJson).take(3).toList();
    } catch (_) {
      return [];
    }
  }

  Future<String?> aliases({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) => dio
      .get(
        '/tag_aliases.json',
        queryParameters: {'page': page, 'limit': limit, ...?query},
        cancelToken: cancelToken,
      )
      .then(unwrapRailsArray)
      .then((response) {
        return (response.data as List)
            .cast<Map<String, dynamic>>()
            .where((e) => e['status'] != 'deleted')
            .map((e) => e['consequent_name'] as String?)
            .firstOrNull;
      });
}
