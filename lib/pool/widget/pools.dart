import 'package:e1547/client/client.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';

class PoolsPage extends StatefulWidget {
  const PoolsPage({super.key, this.search});

  final PoolParams? search;

  @override
  State<StatefulWidget> createState() => _PoolsPageState();
}

class _PoolsPageState extends State<PoolsPage> with RouterDrawerEntryWidget {
  // Whether the page shows galleries instead of pools (Philomena
  // hosts only: e621 has no galleries).
  bool _galleries = false;

  Widget _scaffold({
    required String title,
    required Widget body,
    required bool galleries,
    List<Post> thumbnails = const [],
    Object? error,
  }) {
    return AdaptiveScaffold(
      appBar: DefaultAppBar(
        title: Text(title),
        actions: const [ContextDrawerButton()],
      ),
      floatingActionButton: galleries
          ? const GalleriesPageFab()
          : const PoolsPageFab(),
      drawer: const RouterDrawer(),
      endDrawer: ContextDrawer(
        title: Text(title),
        children: [
          const DrawerDenySwitch(),
          DrawerTagCounter(posts: thumbnails, error: error),
        ],
      ),
      body: LimitedWidthLayout(child: TileLayout(child: body)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    if (isBlueskyHost(client.host)) {
      // Bluesky has no pools: the Pools page lists custom feeds
      // instead (saved feeds signed in, popular feeds as guest),
      // like Twitter lists.
      return AdaptiveScaffold(
        appBar: const DefaultAppBar(
          title: Text('Pools'),
          actions: [ContextDrawerButton()],
        ),
        drawer: const RouterDrawer(),
        body: LimitedWidthLayout(child: const BlueskyFeedsPage()),
      );
    }
    if (isDeviantArtHost(client.host)) {
      // DeviantArt has no pools: the Pools page lists the
      // account's collections and gallery folders instead
      // (guest sees the honest sign-in message).
      return AdaptiveScaffold(
        appBar: const DefaultAppBar(
          title: Text('Pools'),
          actions: [ContextDrawerButton()],
        ),
        drawer: const RouterDrawer(),
        body: LimitedWidthLayout(child: const DeviantArtCollectionsPage()),
      );
    }
    if (isTailspaceHost(client.host)) {
      return const TailspacePoolsPage();
    }
    if (isFurAffinityHost(client.host)) {
      // FurAffinity parent/children chains are synthetic
      // pools: list them (from favorites) instead of a
      // dead-end message.
      return AdaptiveScaffold(
        appBar: const DefaultAppBar(
          title: Text('Pools'),
          actions: [ContextDrawerButton()],
        ),
        drawer: const RouterDrawer(),
        body: LimitedWidthLayout(child: const FurAffinityPoolsPage()),
      );
    }
    if (isSoFurryHost(client.host)) {
      // SoFurry has no pools: the Pools page lists the
      // account's own folders instead (guest sees the honest
      // sign-in/search message).
      return AdaptiveScaffold(
        appBar: const DefaultAppBar(
          title: Text('Pools'),
          actions: [ContextDrawerButton()],
        ),
        drawer: const RouterDrawer(),
        body: LimitedWidthLayout(child: const SoFurryFoldersPage()),
      );
    }
    // Sources without pools say so honestly instead of running a
    // pool query that can only fail ("Failed to load pools").
    final String? noPoolsMessage = isYerfHost(client.host)
        ? 'Yerf has no pools. It is a frozen artist archive; '
              'browse an artist gallery instead.'
        : isPixivHost(client.host)
        ? 'Pixiv has no pools. Multi-page works page through '
              'their children in the detail view.'
        : isRedditHost(client.host)
        ? 'Reddit has no pools. Gallery posts page through '
              'their children in the detail view.'
        : isFurPicHost(client.host)
        ? 'FurPic has no pools in the app.'
        : isCustomHostGalleryHost(client.host)
        ? '${customHostDisplayName(client.host)} has no pools '
              'in the app.'
        : isFursuitDbHost(client.host)
        ? 'db.fursuit.me has no pools in the app. Extra suit '
              'photos are child posts in the gallery.'
        : isWildDreamHost(client.host)
        ? 'WildDream has no pools in the app.'
        : isAnthroArtHost(client.host)
        ? 'anthro.art has no pools in the app. Comic pages are '
              'ordinary posts in the gallery.'
        : null;
    if (noPoolsMessage != null) {
      return AdaptiveScaffold(
        appBar: const DefaultAppBar(
          title: Text('Pools'),
          actions: [ContextDrawerButton()],
        ),
        drawer: const RouterDrawer(),
        body: LimitedWidthLayout(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(noPoolsMessage, textAlign: TextAlign.center),
            ),
          ),
        ),
      );
    }
    if (isTwitterHost(client.host)) {
      // Twitter has no pools: the Pools page lists Twitter lists
      // instead (see TWITTER.md and TwitterListsPage) — no pool
      // query, galleries switch, or pool search sheet applies.
      return AdaptiveScaffold(
        appBar: const DefaultAppBar(
          title: Text('Pools'),
          actions: [ContextDrawerButton()],
        ),
        drawer: const RouterDrawer(),
        body: LimitedWidthLayout(child: const TwitterListsPage()),
      );
    }
    return ChangeNotifierProvider(
      create: (_) => PoolParamsController(widget.search),
      child: ChangeNotifierProvider(
        create: (_) => GalleryParamsController(),
        child: FilterControllerProvider<PostFilter, Post>(
          create: (_) => PostFilter(client),
          keys: (_) => [client],
          child: PoolsHistoryConnector(
            child: _galleries
                ? GalleryPageQueryBuilder(
                    builder: (context, state, query) {
                      final thumbnails =
                          (state.data?.pages.expand((p) => p) ??
                                  const <PhilomenaGallery>[])
                              .map(
                                (g) => g.thumbnailId == null
                                    ? null
                                    : client.posts.postCache.get(
                                        g.thumbnailId!,
                                      ),
                              )
                              .whereType<Post>()
                              .toList();
                      return _scaffold(
                        title: 'Galleries',
                        galleries: true,
                        thumbnails: thumbnails,
                        error: state.error,
                        body: GalleryGrid(
                          state: state,
                          query: query,
                          galleries: _galleries,
                          onGalleriesChanged: (value) =>
                              setState(() => _galleries = value),
                        ),
                      );
                    },
                  )
                : PoolPageQueryBuilder(
                    builder: (context, state, query) {
                      final thumbnails =
                          (state.data?.pages.expand((p) => p) ?? const <Pool>[])
                              .map(
                                (p) => p.postIds.isEmpty
                                    ? null
                                    : client.posts.postCache.get(
                                        p.postIds.first,
                                      ),
                              )
                              .whereType<Post>()
                              .toList();
                      return _scaffold(
                        title: 'Pools',
                        galleries: false,
                        thumbnails: thumbnails,
                        error: state.error,
                        body: PoolGrid(
                          state: state,
                          query: query,
                          galleries: _galleries,
                          onGalleriesChanged: (value) =>
                              setState(() => _galleries = value),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ),
    );
  }
}

/// Header above the pools grid: the Pools/Galleries switch (Philomena
/// hosts only) and the sort order as visible chips, instead of buried
/// in the filter sheet ("Sort by").
class PoolsPageHeader extends StatelessWidget {
  const PoolsPageHeader({
    super.key,
    required this.galleries,
    required this.onGalleriesChanged,
  });

  final bool galleries;
  final ValueChanged<bool> onGalleriesChanged;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PoolParamsController>();
    final bool isPhilomena = isPhilomenaHost(context.watch<Client>().host);
    final PoolOrder? order = controller.value.order;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        if (isPhilomena)
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Pools')),
              ButtonSegment(value: true, label: Text('Galleries')),
            ],
            selected: {galleries},
            onSelectionChanged: (selected) =>
                onGalleriesChanged(selected.first),
          ),
        if (!galleries)
          Wrap(
            spacing: 8,
            children: [
              for (final (String, PoolOrder?) option in <(String, PoolOrder?)>[
                ('Updated', null),
                ('Created', PoolOrder.createdAt),
                ('Size', PoolOrder.postCount),
                ('Name', PoolOrder.name),
              ])
                ChoiceChip(
                  label: Text(option.$1),
                  // The default order is "most recently updated",
                  // so an explicit "updated" and no order selected
                  // are the same.
                  selected: option.$2 == null
                      ? order == null || order == PoolOrder.updatedAt
                      : order == option.$2,
                  onSelected: (_) =>
                      controller.update((p) => p.copyWith(order: option.$2)),
                ),
            ],
          ),
      ],
    );
  }
}

class PoolGrid extends StatelessWidget {
  const PoolGrid({
    super.key,
    required this.state,
    required this.query,
    required this.galleries,
    required this.onGalleriesChanged,
  });

  final InfiniteQueryStatus<List<Pool>, int> state;
  final InfiniteQuery<List<int>, int> query;
  final bool galleries;
  final ValueChanged<bool> onGalleriesChanged;

  @override
  Widget build(BuildContext context) {
    return PullToRefresh(
      onRefresh: query.invalidate,
      child: CustomScrollView(
        primary: true,
        slivers: [
          SliverPadding(
            padding: defaultListPadding.copyWith(bottom: 8),
            sliver: SliverToBoxAdapter(
              child: PoolsPageHeader(
                galleries: galleries,
                onGalleriesChanged: onGalleriesChanged,
              ),
            ),
          ),
          SliverPadding(
            padding: defaultListPadding.copyWith(top: 0),
            sliver: SliverSkeletonPaging<Pool>(
              state: state.paging,
              fetchNextPage: query.getNextPage,
              ghost: PoolGhost.new,
              builder: (context, paging, fetchNextPage) =>
                  PagedSliverMasonryGrid<int, Pool>.count(
                    showNewPageProgressIndicatorAsGridChild: false,
                    showNewPageErrorIndicatorAsGridChild: false,
                    showNoMoreItemsIndicatorAsGridChild: false,
                    state: paging,
                    fetchNextPage: fetchNextPage,
                    crossAxisCount:
                        (TileLayout.of(context).crossAxisCount * 0.5)
                            .round()
                            .clamp(2, 8),
                    crossAxisSpacing: 8,
                    builderDelegate: defaultPagedChildBuilderDelegate<Pool>(
                      onRetry: query.getNextPage,
                      itemBuilder: (context, item, index) =>
                          ImageCacheSizeProvider(
                            size: TileLayout.of(context).tileSize * 2,
                            child: PoolTile(
                              pool: item,
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  // Philomena pools are comic:/series:
                                  // tags, so there is no pool object:
                                  // open the tag's images in the pool
                                  // reader page, oldest first.
                                  builder: (context) =>
                                      isPhilomenaHost(
                                        context.read<Client>().host,
                                      )
                                      ? PhilomenaPoolPage(
                                          tag: item.name.replaceAll(' ', '_'),
                                          title: item.name,
                                        )
                                      : PoolPage(pool: item),
                                ),
                              ),
                            ),
                          ),
                      onEmpty: const Text('No pools'),
                      onError: const Text('Failed to load pools'),
                    ),
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class GalleryGrid extends StatelessWidget {
  const GalleryGrid({
    super.key,
    required this.state,
    required this.query,
    required this.galleries,
    required this.onGalleriesChanged,
  });

  final InfiniteQueryStatus<List<PhilomenaGallery>, int> state;
  final InfiniteQuery<List<int>, int> query;
  final bool galleries;
  final ValueChanged<bool> onGalleriesChanged;

  @override
  Widget build(BuildContext context) {
    return PullToRefresh(
      onRefresh: query.invalidate,
      child: CustomScrollView(
        primary: true,
        slivers: [
          SliverPadding(
            padding: defaultListPadding.copyWith(bottom: 8),
            sliver: SliverToBoxAdapter(
              child: PoolsPageHeader(
                galleries: galleries,
                onGalleriesChanged: onGalleriesChanged,
              ),
            ),
          ),
          SliverPadding(
            padding: defaultListPadding.copyWith(top: 0),
            sliver: SliverSkeletonPaging<PhilomenaGallery>(
              state: state.paging,
              fetchNextPage: query.getNextPage,
              ghost: PhilomenaGalleryGhost.new,
              builder: (context, paging, fetchNextPage) =>
                  PagedSliverMasonryGrid<int, PhilomenaGallery>.count(
                    showNewPageProgressIndicatorAsGridChild: false,
                    showNewPageErrorIndicatorAsGridChild: false,
                    showNoMoreItemsIndicatorAsGridChild: false,
                    state: paging,
                    fetchNextPage: fetchNextPage,
                    crossAxisCount:
                        (TileLayout.of(context).crossAxisCount * 0.5)
                            .round()
                            .clamp(2, 8),
                    crossAxisSpacing: 8,
                    builderDelegate:
                        defaultPagedChildBuilderDelegate<PhilomenaGallery>(
                          onRetry: query.getNextPage,
                          itemBuilder: (context, item, index) =>
                              ImageCacheSizeProvider(
                                size: TileLayout.of(context).tileSize * 2,
                                child: GalleryTile(
                                  gallery: item,
                                  onPressed: () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      // Philomena has no gallery
                                      // page to open: open the
                                      // gallery's images oldest
                                      // first, the reading order.
                                      builder: (context) => PostsPage(
                                        params: PostParams(
                                          tags:
                                              'gallery_id:${item.id} order:id',
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          onEmpty: const Text('No galleries'),
                          onError: const Text('Failed to load galleries'),
                        ),
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

/// FurAffinity synthetic pools: parent/children chains found
/// in the account's favorites, each opening the chain pool
/// reader (About/subscribe/marks/Send to Comics included).
class FurAffinityPoolsPage extends StatefulWidget {
  const FurAffinityPoolsPage({super.key});
  @override
  State<FurAffinityPoolsPage> createState() => _FurAffinityPoolsPageState();
}

class _FurAffinityPoolsPageState extends State<FurAffinityPoolsPage> {
  late final Future<({List<Post> pools, int scanned, bool exhausted})> _future =
      _load();

  /// Favorite list rows are partials (no parent/children), so
  /// each favorite is detail-fetched sequentially (the FA
  /// client's own pacing/session applies; cookies stay in the
  /// app) and its prev/next chain walked back to the true
  /// root. Scans up to three favorites pages per open.
  Future<({List<Post> pools, int scanned, bool exhausted})> _load() async {
    final Client client = context.read<Client>();
    final Map<int, Post> details = {};
    Future<Post?> detail(int id) async {
      final Post? cached = details[id];
      if (cached != null) return cached;
      try {
        final Post post = await client.posts.get(id: id);
        details[id] = post;
        return post;
      } on FurAffinityChallengeException {
        rethrow;
      } on Object {
        return null;
      }
    }

    final Set<int> roots = {};
    final List<Post> pools = [];
    int scanned = 0;
    bool exhausted = false;
    for (int page = 1; page <= 3 && !exhausted; page++) {
      final List<Post> favorites = await client.posts.favorites(page: page);
      if (favorites.isEmpty) {
        exhausted = true;
        break;
      }
      for (final Post favorite in favorites) {
        scanned++;
        final Post? post = await detail(favorite.id);
        if (post == null) continue;
        final bool inChain =
            (post.pools?.isNotEmpty ?? false) ||
            post.relationships.parentId != null ||
            post.relationships.children.isNotEmpty;
        if (!inChain) continue;
        // Walk prev links to the true first page.
        Post rootPost = post;
        final Set<int> walked = {post.id};
        while (rootPost.relationships.parentId != null &&
            walked.add(rootPost.relationships.parentId!) &&
            walked.length < 200) {
          final Post? prev = await detail(rootPost.relationships.parentId!);
          if (prev == null) break;
          rootPost = prev;
        }
        if (roots.add(rootPost.id)) pools.add(rootPost);
      }
    }
    return (pools: pools, scanned: scanned, exhausted: exhausted);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<({List<Post> pools, int scanned, bool exhausted})>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text('${snapshot.error}'));
        }
        final List<Post>? pools = snapshot.data?.pools;
        if (pools == null) {
          return const Center(child: HexagonalLoadingIndicator());
        }
        if (pools.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'No multi-page pools found in the '
                '${snapshot.data!.scanned} favorites scanned'
                '${snapshot.data!.exhausted ? '' : ' (first 3 pages)'}. '
                'Favorite a comic page and its parent/children '
                'pool appears here; every post detail also '
                'links its Pool.',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        return GridView.builder(
          padding: const EdgeInsets.all(12),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 220,
            childAspectRatio: 0.72,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
          ),
          itemCount: pools.length,
          itemBuilder: (context, i) {
            final Post post = pools[i];
            final int root =
                post.pools?.firstOrNull ??
                post.relationships.parentId ??
                post.id;
            final String title = post.description.split('\n').first.trim();
            return Card(
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => SyntheticChainPoolPage(
                      title: title.isEmpty ? 'FurAffinity pool' : title,
                      rootId: root,
                      poolKey: 'parent:$root',
                      shareUrl: 'https://www.furaffinity.net/view/$root/',
                    ),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: post.preview == null
                          ? const Center(child: Icon(Icons.auto_stories))
                          : Image.network(
                              post.preview!,
                              fit: BoxFit.cover,
                              width: double.infinity,
                            ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        title.isEmpty ? 'FurAffinity pool' : title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
