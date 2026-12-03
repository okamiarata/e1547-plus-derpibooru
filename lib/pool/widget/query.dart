import 'package:e1547/client/client.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

class PoolPageQueryBuilder extends StatefulWidget {
  const PoolPageQueryBuilder({super.key, required this.builder});

  final PageQueryBuilderCallback<Pool, int> builder;

  @override
  State<PoolPageQueryBuilder> createState() => _PoolPageQueryBuilderState();
}

class _PoolPageQueryBuilderState extends State<PoolPageQueryBuilder> {
  final Object _filterKey = Object();
  FilterController<Post>? _filter;

  // The pools page query, for re-sorting when background pool dates
  // arrive (see [PoolClient.philomenaPoolDatesVersion]).
  InfiniteQuery<List<int>, int>? _query;
  ValueNotifier<int>? _datesVersion;
  int _seenDatesVersion = 0;

  @override
  void dispose() {
    _datesVersion?.removeListener(_onDatesVersion);
    _filter?.untrack(_filterKey);
    super.dispose();
  }

  void _onDatesVersion() {
    final ValueNotifier<int>? version = _datesVersion;
    if (version == null || version.value == _seenDatesVersion) return;
    _seenDatesVersion = version.value;
    _query?.invalidate();
  }

  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    final controller = context.watch<PoolParamsController>();
    final query = client.pools.usePage(query: controller.value.toQuery());
    _query = query;
    // Re-sort when the background fill adds new pool dates. The
    // listener is re-attached when the client changes (a new identity
    // rebuilds the client and its version notifier).
    final ValueNotifier<int> version = client.pools.philomenaPoolDatesVersion;
    if (!identical(_datesVersion, version)) {
      _datesVersion?.removeListener(_onDatesVersion);
      _datesVersion = version;
      _seenDatesVersion = version.value;
      version.addListener(_onDatesVersion);
    }
    final filter = context.watch<FilterController<Post>?>();
    if (!identical(_filter, filter)) {
      _filter?.untrack(_filterKey);
      _filter = filter;
    }

    return PagedQueryBuilder(
      query: query,
      getItem: (id) => client.pools.useGet(id: id, vendored: true),
      builder: (context, state) {
        for (final pagePools in state.data?.pages ?? const <List<Pool>>[]) {
          final thumbs = pagePools
              .map((p) => p.postIds.isEmpty ? null : p.postIds.first)
              .whereType<int>()
              .toList();
          if (thumbs.isNotEmpty) {
            client.posts.useByIds(ids: thumbs).fetch();
          }
        }
        if (filter != null) {
          final thumbnails = (state.data?.pages.expand((p) => p) ?? const [])
              .map(
                (p) => p.postIds.isEmpty
                    ? null
                    : client.posts.postCache.get(p.postIds.first),
              )
              .whereType<Post>()
              .toList();
          filter.track(_filterKey, thumbnails);
        }
        return QueryFilter<Pool, int>(
          state: state,
          builder: (context, state) => widget.builder(context, state, query),
        );
      },
    );
  }
}

class GalleryPageQueryBuilder extends StatefulWidget {
  const GalleryPageQueryBuilder({super.key, required this.builder});

  final PageQueryBuilderCallback<PhilomenaGallery, int> builder;

  @override
  State<GalleryPageQueryBuilder> createState() =>
      _GalleryPageQueryBuilderState();
}

class _GalleryPageQueryBuilderState extends State<GalleryPageQueryBuilder> {
  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    final controller = context.watch<PoolParamsController>();
    // The pools search sheet's name field doubles as the gallery
    // title search; the other filters do not apply to galleries.
    final query = client.pools.useGalleriesPage(title: controller.value.name);
    return PagedQueryBuilder(
      query: query,
      getItem: (id) => client.pools.useGallery(id: id, vendored: true),
      builder: (context, state) {
        for (final pageGalleries
            in state.data?.pages ?? const <List<PhilomenaGallery>>[]) {
          final thumbs = pageGalleries
              .map((g) => g.thumbnailId)
              .whereType<int>()
              .toList();
          if (thumbs.isNotEmpty) {
            client.posts.useByIds(ids: thumbs).fetch();
          }
        }
        return QueryFilter<PhilomenaGallery, int>(
          state: state,
          builder: (context, state) => widget.builder(context, state, query),
        );
      },
    );
  }
}
