import 'package:dio/dio.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/wiki/wiki.dart';

class WikiClient {
  WikiClient({required this.dio});

  final Dio dio;

  Future<Wiki> get({required int id, CancelToken? cancelToken}) =>
      _get(id.toString(), cancelToken: cancelToken);

  Future<Wiki> getByTitle({required String title, CancelToken? cancelToken}) =>
      _get(title, cancelToken: cancelToken);

  void _throwIfBluesky() {
    if (isBlueskyHost(dio.options.baseUrl)) {
      throw UnsupportedError('Bluesky has no wiki.');
    }
    if (isPixivHost(dio.options.baseUrl)) {
      throw UnsupportedError('Pixiv has no wiki.');
    }
    if (isRedditHost(dio.options.baseUrl)) {
      throw UnsupportedError('Reddit has no wiki in the app.');
    }
    if (isAnthroArtHost(dio.options.baseUrl)) {
      throw UnsupportedError('anthro.art has no wiki in the app.');
    }
    if (isInkbunnyHost(dio.options.baseUrl)) {
      throw UnsupportedError('Inkbunny has no wiki in the app.');
    }
    if (isRule34Host(dio.options.baseUrl)) {
      throw UnsupportedError('Rule34 (Kurosearch) has no wiki in the app.');
    }
    if (isReadOnlyCustomHostGalleryHost(dio.options.baseUrl)) {
      throw UnsupportedError(
        '${customHostDisplayName(dio.options.baseUrl)} has no '
        'wiki in the app.',
      );
    }
    if (isWildDreamHost(dio.options.baseUrl)) {
      throw UnsupportedError('WildDream has no wiki in the app.');
    }
    if (isSoFurryHost(dio.options.baseUrl)) {
      throw UnsupportedError('SoFurry has no wiki in the app.');
    }
    if (isFursuitDbHost(dio.options.baseUrl)) {
      throw UnsupportedError('db.fursuit.me has no wiki in the app.');
    }
  }

  Future<Wiki> _get(String lookup, {CancelToken? cancelToken}) {
    _throwIfBluesky();
    return dio
        .get('/wiki_pages/$lookup.json', cancelToken: cancelToken)
        .then((response) => E621Wiki.fromJson(response.data));
  }

  Future<List<Wiki>> page({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) {
    _throwIfBluesky();
    return dio
        .get(
          '/wiki_pages.json',
          queryParameters: {'page': page, 'limit': limit, ...?query},
          cancelToken: cancelToken,
        )
        .then(unwrapRailsArray)
        .then(
          (response) =>
              (response.data as List).map<Wiki>(E621Wiki.fromJson).toList(),
        );
  }
}
