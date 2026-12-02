import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';

class PoolClient {
  PoolClient({required this.dio, required this.identity});

  final Dio dio;
  final Identity identity;

  bool get _isPhilomena => isPhilomenaHost(identity.host);

  /// Query parameters authenticating a Philomena request, or empty
  /// when anonymous.
  Map<String, String> get _philomenaAuth =>
      philomenaAuthQuery(identity.headers);

  Future<Pool> get({required int id, CancelToken? cancelToken}) {
    if (_isPhilomena) {
      return _getPhilomena(id: id, cancelToken: cancelToken);
    }
    return dio
        .get('/pools/$id.json', cancelToken: cancelToken)
        .then((response) => E621Pool.fromJson(response.data));
  }

  Future<List<Pool>> page({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) {
    if (_isPhilomena) {
      return _pagePhilomena(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    return dio
        .get(
          '/pools.json',
          queryParameters: {'page': page, 'limit': limit, ...?query},
          cancelToken: cancelToken,
        )
        .then(unwrapRailsArray)
        .then(
          (response) => (response.data as List)
              .map<Pool>((e) => E621Pool.fromJson(e))
              .toList(),
        );
  }

  Future<List<Pool>> byIds({
    required List<int> ids,
    CancelToken? cancelToken,
  }) async {
    if (_isPhilomena) {
      // No bulk lookup: one tag search per id, skipping tags that no
      // longer resolve instead of failing the whole page.
      final List<Pool?> pools = await Future.wait(
        ids.map((id) async {
          try {
            return await get(id: id, cancelToken: cancelToken);
          } on Object catch (_) {
            return null;
          }
        }),
      );
      return pools.whereType<Pool>().toList();
    }
    return page(
      limit: ids.length,
      query: {'search[id]': ids.join(',')},
      cancelToken: cancelToken,
    );
  }

  /// Philomena has no pools, so the Pools page lists `comic:` and
  /// `series:` tags as pools (see `PhilomenaPool`). The tag search
  /// sorts by image count descending by default, which is the order
  /// the page shows; a name search matches inside the tag name
  /// (`comic:*<name>*`). The `updated_at` and `created_at` orders
  /// come from the pools' images instead (see
  /// `philomenaTagImageDate`): tags carry no dates.
  Future<Pool> _getPhilomena({
    required int id,
    CancelToken? cancelToken,
  }) async {
    final Response response = await dio.get(
      '/api/v1/json/search/tags',
      queryParameters: {
        'q': 'id:$id',
        'per_page': 1,
        ..._philomenaAuth,
      }.toQuery(),
      cancelToken: cancelToken,
    );
    final Object? rawTags = (response.data as Map<String, dynamic>)['tags'];
    final List<dynamic> tags = rawTags is List ? rawTags : [];
    if (tags.isEmpty) {
      throw UnsupportedError('Pool #$id not found on this host');
    }
    return PhilomenaPool.fromTag(PhilomenaTag.fromJson(tags.first));
  }

  Future<List<Pool>> _pagePhilomena({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final int perPage = limit ?? 75;
    final String? name = query?['search[name_matches]'];
    // Philomena pools default to most recently updated, not biggest:
    // the site has no pool dates, and ordering by image count buries
    // the series that are actually active.
    final String order = query?['search[order]'] ?? 'updated_at';
    String pattern(String namespace) => name == null || name.trim().isEmpty
        ? '$namespace:*'
        : '$namespace:*${name.trim()}*';
    Future<List<Tag>> search(String q) async {
      // The tag searches are the only unprotected network calls in
      // a page load: if either throws, the whole page fails, and on
      // a mobile connection a transient failure is a matter of time
      // (the page then loads fine on "Try again"). Retry a few times
      // instead of making the user tap.
      for (int attempt = 0; attempt < 3; attempt++) {
        try {
          final Response response = await dio.get(
            '/api/v1/json/search/tags',
            queryParameters: {
              'q': q,
              'page': page ?? 1,
              'per_page': perPage,
              ..._philomenaAuth,
            }.toQuery(),
            cancelToken: cancelToken,
          );
          final Object? rawTags =
              (response.data as Map<String, dynamic>)['tags'];
          final List<dynamic> tags = rawTags is List ? rawTags : [];
          return tags.map<Tag>(PhilomenaTag.fromJson).toList();
        } on Object catch (_) {
          if (attempt == 2) rethrow;
          await Future<void>.delayed(
            Duration(milliseconds: 500 * (attempt + 1)),
          );
        }
      }
      throw StateError('unreachable');
    }

    final List<List<Tag>> results = await Future.wait([
      search(pattern('comic')),
      search(pattern('series')),
    ]);
    final List<Tag> tags = [...results[0], ...results[1]];
    // Both searches come back sorted by image count descending;
    // merge them so the page stays in that order.
    tags.sort((a, b) => b.count.compareTo(a.count));
    if (order == 'name') {
      tags.sort((a, b) => a.name.compareTo(b.name));
      return tags.map(PhilomenaPool.fromTag).toList();
    }
    if (order == 'updated_at' || order == 'created_at') {
      // The tag search has no date order and tags carry no dates,
      // so each pool's date comes from its images: the newest image
      // is when the pool was last updated, the oldest is when it
      // started. One small search per pool, in batches of 25, before
      // the page can be ordered; the page query itself is cached, so
      // revisiting the page does not repeat them. A single lookup
      // must never fail the whole page (a page costs ~100 lookups,
      // so on a mobile connection one of them is bound to fail
      // eventually): a pool whose date cannot be read sorts last
      // instead, like a pool with no images.
      final bool newest = order == 'updated_at';
      final List<DateTime?> dates = [];
      const int batchSize = 25;
      for (int i = 0; i < tags.length; i += batchSize) {
        final List<Tag> batch = tags.skip(i).take(batchSize).toList();
        dates.addAll(
          await Future.wait(
            batch.map((tag) async {
              try {
                return await philomenaTagImageDate(
                  dio,
                  identity.headers,
                  tag.name,
                  newest: newest,
                  cancelToken: cancelToken,
                );
              } on Object catch (_) {
                return null;
              }
            }),
          ),
        );
      }
      final List<(Tag, DateTime?)> paired = [
        for (int i = 0; i < tags.length; i++) (tags[i], dates[i]),
      ];
      paired.sort((a, b) {
        final DateTime? dateA = a.$2;
        final DateTime? dateB = b.$2;
        if (dateA == null && dateB == null) return 0;
        if (dateA == null) return 1;
        if (dateB == null) return -1;
        return dateB.compareTo(dateA);
      });
      return paired.map((e) => PhilomenaPool.fromTag(e.$1)).toList();
    }
    return tags.map(PhilomenaPool.fromTag).toList();
  }
}
