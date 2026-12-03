import 'package:e1547/pool/pool.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';

final Expando<QueryLoader<int, Pool>> _poolLoaders = Expando();
final Expando<QueryLoader<int, PhilomenaGallery>> _galleryLoaders = Expando();

extension PoolQuerying on PoolClient {
  static const queryDomain = 'pools';
  static const galleryQueryDomain = 'galleries';

  List<Object> get queryKey => dio.identityQueryKey(queryDomain);

  List<Object> get galleryQueryKey => dio.identityQueryKey(galleryQueryDomain);

  CachedQuery get queryCache => dio.queryCache!;

  QueryBridge<Pool, int> get poolCache =>
      queryCache.bridge(queryKey, fromJson: Pool.fromJson);

  QueryBridge<PhilomenaGallery, int> get galleryCache =>
      queryCache.bridge(galleryQueryKey, fromJson: PhilomenaGallery.fromJson);

  QueryLoader<int, Pool> get poolLoader => _poolLoaders[this] ??= poolCache
      .loader((ids) => byIds(ids: ids), limit: maxPageLimit);

  /// Galleries have no fetch-by-id endpoint (a show request is a
  /// 404), so this loader never runs: gallery tiles only ever read
  /// galleries the page already saved into [galleryCache].
  QueryLoader<int, PhilomenaGallery> get galleryLoader =>
      _galleryLoaders[this] ??= galleryCache.loader(
        (ids) async => throw UnsupportedError(
          'Galleries cannot be loaded by id: Philomena has no '
          'fetch-by-id endpoint.',
        ),
        limit: maxPageLimit,
      );

  Query<Pool> useGet({required int id, bool? vendored}) => Query(
    cache: queryCache,
    key: [...queryKey, id],
    queryFn: () => poolLoader.require(id),
    config: poolCache.getConfig(vendored: vendored),
  );

  Query<PhilomenaGallery> useGallery({required int id, bool? vendored}) =>
      Query(
        cache: queryCache,
        key: [...galleryQueryKey, id],
        queryFn: () => galleryLoader.require(id),
        config: galleryCache.getConfig(vendored: vendored),
      );

  InfiniteQuery<List<int>, int> usePage({required QueryMap? query}) =>
      InfiniteQuery<List<int>, int>(
        cache: queryCache,
        key: [...queryKey, query],
        getNextArg: (state) => state.nextPage,
        config: pagedIdConfig(),
        queryFn: (key) =>
            page(page: key, query: query).then(poolCache.savePage),
      );

  InfiniteQuery<List<int>, int> useGalleriesPage({GalleryParams? params}) =>
      InfiniteQuery<List<int>, int>(
        cache: queryCache,
        // The key must stay JSON-encodable: cached_query stringifies
        // it with jsonEncode, and a GalleryParams object has no
        // toJson — putting the object itself here threw synchronously
        // in build and blanked the whole Galleries page (2026-12-02).
        // The sorted query map carries the same values.
        key: [
          ...galleryQueryKey,
          params?.toQuery() ?? const <String, String>{},
        ],
        getNextArg: (state) => state.nextPage,
        config: pagedIdConfig(),
        queryFn: (key) => searchGalleries(
          title: params?.title,
          description: params?.description,
          creator: params?.creator,
          imageId: params?.imageId,
          order: params?.order,
          page: key,
        ).then(galleryCache.savePage),
      );
}
