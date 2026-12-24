import 'dart:async';

import 'package:e1547/client/client.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';

class PoolsPage extends StatefulWidget {
  const PoolsPage({super.key, this.search, this.initialMyPools = false});

  final PoolParams? search;

  /// §722: ToonKotsu Collections land in My Pools.
  final bool initialMyPools;

  @override
  State<StatefulWidget> createState() => _PoolsPageState();
}

class _PoolsPageState extends State<PoolsPage> with RouterDrawerEntryWidget {
  // Whether the page shows galleries instead of pools (Philomena
  // hosts only: e621 has no galleries).
  bool _galleries = false;

  // §425: Pools · My Pools — local pools created from a
  // Gallery multiple selection, shown for every source
  // (they are local, not the source's pools).
  late bool _myPools = widget.initialMyPools;

  void _onTabChanged(int tab) => setState(() {
    _myPools = tab == 2;
    _galleries = tab == 1;
  });

  /// §450: Pools / Galleries / My Pools in ONE segmented
  /// row under the header (never above the app bar, where
  /// it rendered inside the status bar).
  Widget _tabSwitch({bool showGalleries = false}) => PoolsTabSwitch(
    galleries: _galleries,
    myPools: _myPools,
    showGalleries: showGalleries,
    onTabChanged: _onTabChanged,
  );

  Widget _withTabSwitch(Widget body, {bool showGalleries = false}) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: _tabSwitch(showGalleries: showGalleries),
      ),
      Expanded(child: body),
    ],
  );

  @override
  Widget build(BuildContext context) {
    LocalPools.instance.load();
    if (!_myPools) return _buildSourcePools(context);
    final bool showGalleries = isPhilomenaHost(context.watch<Client>().host);
    return AdaptiveScaffold(
      appBar: DefaultAppBar(
        title: Text(context.tr('Pools')),
        actions: [GalleryQuiltToggleButton(), ContextDrawerButton()],
      ),
      drawer: routerDrawerFor(context),
      body: _withTabSwitch(
        LimitedWidthLayout(child: const MyLocalPoolsView()),
        showGalleries: showGalleries,
      ),
    );
  }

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
        actions: const [GalleryQuiltToggleButton(), ContextDrawerButton()],
      ),
      floatingActionButton: galleries
          ? const GalleriesPageFab()
          : const PoolsPageFab(),
      drawer: routerDrawerFor(context),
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

  Widget _buildSourcePools(BuildContext context) {
    final client = context.watch<Client>();
    if (isBlueskyHost(client.host)) {
      // Bluesky has no pools: the Pools page lists custom feeds
      // instead (saved feeds signed in, popular feeds as guest),
      // like Twitter lists.
      return AdaptiveScaffold(
        appBar: DefaultAppBar(
          title: Text(context.tr('Pools')),
          actions: [GalleryQuiltToggleButton(), ContextDrawerButton()],
        ),
        drawer: routerDrawerFor(context),
        body: _withTabSwitch(
          LimitedWidthLayout(child: const BlueskyFeedsPage()),
        ),
      );
    }
    if (isDeviantArtHost(client.host)) {
      // DeviantArt has no pools: the Pools page lists the
      // account's collections and gallery folders instead
      // (guest sees the honest sign-in message).
      return AdaptiveScaffold(
        appBar: DefaultAppBar(
          title: Text(context.tr('Pools')),
          actions: [GalleryQuiltToggleButton(), ContextDrawerButton()],
        ),
        drawer: routerDrawerFor(context),
        body: _withTabSwitch(
          LimitedWidthLayout(child: const DeviantArtCollectionsPage()),
        ),
      );
    }
    if (isYerfHost(client.host)) {
      // Yerf has no pools: each artist's posts are a
      // synthetic pool (Okami, 2026-12-09).
      return AdaptiveScaffold(
        appBar: DefaultAppBar(
          title: Text(context.tr('Pools')),
          actions: [GalleryQuiltToggleButton(), ContextDrawerButton()],
        ),
        drawer: routerDrawerFor(context),
        body: _withTabSwitch(
          LimitedWidthLayout(
            child: YerfPoolsPage(initialQuery: widget.search?.name ?? ''),
          ),
        ),
      );
    }
    if (isTailspaceHost(client.host)) {
      return TailspacePoolsPage(
        initialQuery: widget.search?.name ?? '',
        header: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: _tabSwitch(),
        ),
      );
    }
    if (isPixivHost(client.host)) {
      // Pixiv Collections are synthetic pools: the Pools page
      // is the Collections index (/collections).
      return AdaptiveScaffold(
        appBar: DefaultAppBar(
          title: Text(context.tr('Pools')),
          actions: [GalleryQuiltToggleButton(), ContextDrawerButton()],
        ),
        drawer: routerDrawerFor(context),
        body: _withTabSwitch(
          LimitedWidthLayout(
            child: PixivCollectionsPage(
              initialQuery: widget.search?.name ?? '',
            ),
          ),
        ),
      );
    }
    if (isFurAffinityHost(client.host)) {
      // FurAffinity parent/children chains are synthetic
      // pools: list them (from favorites) instead of a
      // dead-end message.
      return AdaptiveScaffold(
        appBar: DefaultAppBar(
          title: Text(context.tr('Pools')),
          actions: [GalleryQuiltToggleButton(), ContextDrawerButton()],
        ),
        drawer: routerDrawerFor(context),
        body: _withTabSwitch(
          LimitedWidthLayout(
            child: FurAffinityPoolsPage(
              key: ValueKey(
                '${client.identity.host}|${client.identity.username}',
              ),
            ),
          ),
        ),
      );
    }
    if (isWildDreamHost(client.host)) {
      // WildDream Collection (Comic) folders are its pools.
      return AdaptiveScaffold(
        appBar: DefaultAppBar(
          title: Text(context.tr('Pools')),
          actions: [GalleryQuiltToggleButton(), ContextDrawerButton()],
        ),
        drawer: routerDrawerFor(context),
        body: _withTabSwitch(
          LimitedWidthLayout(
            child: WildDreamPoolsPage(initialQuery: widget.search?.name ?? ''),
          ),
        ),
      );
    }
    if (isFListHost(client.host)) {
      // F-List has no pools: the images linked to a
      // character are that character's pool (Okami,
      // 2026-12-11, e.g. Nick's images).
      return AdaptiveScaffold(
        appBar: DefaultAppBar(
          title: Text(context.tr('Pools')),
          actions: [GalleryQuiltToggleButton(), ContextDrawerButton()],
        ),
        drawer: routerDrawerFor(context),
        body: _withTabSwitch(
          LimitedWidthLayout(
            child: FListPoolsPage(initialQuery: widget.search?.name ?? ''),
          ),
        ),
      );
    }
    if (isSoFurryHost(client.host)) {
      // SoFurry author folders are synthetic pools: the Pools
      // page lists the account's own folders (guest sees the
      // honest sign-in/search message).
      return AdaptiveScaffold(
        appBar: DefaultAppBar(
          title: Text(context.tr('Pools')),
          actions: [GalleryQuiltToggleButton(), ContextDrawerButton()],
        ),
        drawer: routerDrawerFor(context),
        body: _withTabSwitch(
          LimitedWidthLayout(child: const SoFurryFoldersPage()),
        ),
      );
    }
    if (isNewgroundsHost(client.host)) {
      // §875: Newgrounds Comics are its pools (Okami
      // 2026-12-21), newest/hottest grid.
      return AdaptiveScaffold(
        appBar: DefaultAppBar(
          title: Text(context.tr('Pools')),
          actions: [GalleryQuiltToggleButton(), ContextDrawerButton()],
        ),
        drawer: routerDrawerFor(context),
        body: _withTabSwitch(
          LimitedWidthLayout(child: const NewgroundsComicsPoolsPage()),
        ),
      );
    }
    // Sources without pools say so honestly instead of running a
    // pool query that can only fail ("Failed to load pools").
    final String? noPoolsMessage = isRedditHost(client.host)
        ? 'Reddit has no pools. Gallery posts page through '
              'their children in the detail view.'
        : isFurPicHost(client.host)
        ? 'FurPic has no pools in the app.'
        : isCustomHostGalleryHost(client.host) &&
              !isEhentaiFamilyHost(client.host)
        ? '${customHostDisplayName(client.host)} has no pools '
              'in the app.'
        : isFursuitDbHost(client.host)
        ? 'db.fursuit.me has no pools in the app. Extra suit '
              'photos are child posts in the gallery.'
        : isBoothHost(client.host)
        ? 'BOOTH pools are multi-image items: open one in '
              'the gallery and its images are the pool. '
              'Creator shops are in the gallery (user:<shop>).'
        : isAnthroArtHost(client.host)
        ? 'anthro.art has no pools in the app. Comic pages are '
              'ordinary posts in the gallery.'
        // §816: Hanime/Tumblr/PawPalz have no pools; the
        // generic pool query only failed («Failed to
        // load pools», Okami 2026-12-20). Newgrounds
        // Comics are pools since §875, above.
        : isHanimeHost(client.host)
        ? 'Hanime has no pools in the app. Your local pools '
              'are in My Pools.'
        : isTumblrHost(client.host)
        ? 'Tumblr has no pools in the app. Your local pools '
              'are in My Pools.'
        : isPawpalzHost(client.host)
        ? 'PawPalz has no pools in the app. Your local pools '
              'are in My Pools.'
        : null;
    if (noPoolsMessage != null) {
      return AdaptiveScaffold(
        appBar: DefaultAppBar(
          title: Text(context.tr('Pools')),
          actions: [GalleryQuiltToggleButton(), ContextDrawerButton()],
        ),
        drawer: routerDrawerFor(context),
        body: _withTabSwitch(
          LimitedWidthLayout(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(noPoolsMessage, textAlign: TextAlign.center),
              ),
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
        appBar: DefaultAppBar(
          title: Text(context.tr('Pools')),
          actions: [GalleryQuiltToggleButton(), ContextDrawerButton()],
        ),
        drawer: routerDrawerFor(context),
        body: _withTabSwitch(
          LimitedWidthLayout(child: const TwitterListsPage()),
        ),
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
                        title: context.tr('Galleries'),
                        galleries: true,
                        thumbnails: thumbnails,
                        error: state.error,
                        body: GalleryGrid(
                          state: state,
                          query: query,
                          galleries: _galleries,
                          onTabChanged: _onTabChanged,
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
                        title: context.tr('Pools'),
                        galleries: false,
                        thumbnails: thumbnails,
                        error: state.error,
                        body: PoolGrid(
                          state: state,
                          query: query,
                          galleries: _galleries,
                          onTabChanged: _onTabChanged,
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

/// §450: Pools / Galleries / My Pools as one segmented
/// row under the header. My Pools (local pools from a
/// Gallery selection, §425) sits beside Pools/Galleries
/// instead of above the app bar in the status bar.
class PoolsTabSwitch extends StatelessWidget {
  const PoolsTabSwitch({
    super.key,
    required this.galleries,
    required this.myPools,
    required this.showGalleries,
    required this.onTabChanged,
  });

  final bool galleries;
  final bool myPools;
  final bool showGalleries;

  /// 0 Pools, 1 Galleries, 2 My Pools.
  final ValueChanged<int> onTabChanged;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: LocalPools.instance.version,
      builder: (context, _, _) {
        final int count = LocalPools.instance.all().length;
        return SizedBox(
          width: double.infinity,
          child: SegmentedButton<int>(
            showSelectedIcon: false,
            expandedInsets: EdgeInsets.zero,
            segments: [
              ButtonSegment(
                value: 0,
                icon: Icon(Icons.collections),
                label: Text(context.tr('Pools')),
              ),
              if (showGalleries)
                ButtonSegment(
                  value: 1,
                  icon: Icon(Icons.photo_library_outlined),
                  label: Text(context.tr('Galleries')),
                ),
              ButtonSegment(
                value: 2,
                icon: const Icon(Icons.folder_special_outlined),
                label: Text('My Pools${count == 0 ? '' : ' ($count)'}'),
              ),
            ],
            selected: {myPools ? 2 : (galleries ? 1 : 0)},
            onSelectionChanged: (selected) => onTabChanged(selected.first),
          ),
        );
      },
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
    required this.onTabChanged,
  });

  final bool galleries;

  /// 0 Pools, 1 Galleries, 2 My Pools (§450).
  final ValueChanged<int> onTabChanged;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PoolParamsController>();
    final bool isPhilomena = isPhilomenaHost(context.watch<Client>().host);
    final PoolOrder? order = controller.value.order;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        PoolsTabSwitch(
          galleries: galleries,
          myPools: false,
          showGalleries: isPhilomena,
          onTabChanged: onTabChanged,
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
    required this.onTabChanged,
  });

  final InfiniteQueryStatus<List<Pool>, int> state;
  final InfiniteQuery<List<int>, int> query;
  final bool galleries;
  final ValueChanged<int> onTabChanged;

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
                onTabChanged: onTabChanged,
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
                    crossAxisCount: TileLayout.of(context).gridColumns > 0
                        ? TileLayout.of(context).gridColumns
                        : (TileLayout.of(context).crossAxisCount * 0.5)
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
                      onEmpty: Text(context.tr('No pools')),
                      onError: Text(context.tr('Failed to load pools')),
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
    required this.onTabChanged,
  });

  final InfiniteQueryStatus<List<PhilomenaGallery>, int> state;
  final InfiniteQuery<List<int>, int> query;
  final bool galleries;
  final ValueChanged<int> onTabChanged;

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
                onTabChanged: onTabChanged,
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
                    crossAxisCount: TileLayout.of(context).gridColumns > 0
                        ? TileLayout.of(context).gridColumns
                        : (TileLayout.of(context).crossAxisCount * 0.5)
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
                          onEmpty: Text(context.tr('No galleries')),
                          onError: Text(context.tr('Failed to load galleries')),
                        ),
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Loads one page of FurAffinity favorites for [FurAffinityPoolsPage].
typedef FurAffinityFavoritesLoader =
    Future<List<Post>> Function(int page, CancelToken cancelToken);

/// Loads one FurAffinity submission detail for [FurAffinityPoolsPage].
typedef FurAffinityDetailLoader =
    Future<Post> Function(int id, CancelToken cancelToken);

class _FurAffinityPoolScanPaused implements Exception {
  const _FurAffinityPoolScanPaused();
}

/// FurAffinity synthetic pools: parent/children chains found
/// in the account's favorites, each opening the chain pool
/// reader (About/subscribe/marks/Send to Comics included).
///
/// Favorite list rows are partials (no parent/children), so each
/// favorite needs a detail fetch, and FurAffinity page requests
/// are serialized and paced to one start per second. Scanning
/// three favorites pages can therefore take minutes: the scan
/// runs in bounded, resumable slices, shows pools and progress
/// as it goes, and always ends a slice as pools found, an honest
/// empty/partial state, or an error with Try again — never as a
/// bare spinner. Leaving the page or tapping Stop cancels the
/// in-flight request and stops the scan from monopolizing the
/// FurAffinity request gate.
class FurAffinityPoolsPage extends StatefulWidget {
  const FurAffinityPoolsPage({
    super.key,
    this.scanBudget = const Duration(seconds: 45),
    this.maxFavoritesPages = 3,
    this.favoritesLoader,
    this.detailLoader,
  });

  /// How long one scan slice may run before pausing with a
  /// Continue scanning action.
  final Duration scanBudget;

  /// Favorites pages scanned per complete scan.
  final int maxFavoritesPages;

  /// Injectable loaders for tests; production reads through the
  /// signed-in FurAffinity client (cookies stay in the app).
  final FurAffinityFavoritesLoader? favoritesLoader;
  final FurAffinityDetailLoader? detailLoader;

  @override
  State<FurAffinityPoolsPage> createState() => _FurAffinityPoolsPageState();
}

class _FurAffinityPoolsPageState extends State<FurAffinityPoolsPage> {
  bool _started = false;
  bool _loading = false;
  bool _complete = false;
  bool _exhausted = false;
  bool _paused = false;
  bool _stopped = false;
  Object? _error;

  final List<Post> _pools = [];
  final Set<int> _roots = {};
  final List<({FurAffinityFolder folder, Post cover})> _folders = [];
  final Set<int> _folderIds = {};
  final Map<int, Post> _details = {};
  int _scanned = 0;
  int _failed = 0;
  int _nextPage = 1;
  List<Post> _pendingFavorites = const [];
  int _favoriteIndex = 0;
  Post? _chainPost;
  Set<int> _chainWalked = {};

  CancelToken? _cancelToken;
  int _generation = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _startScan();
  }

  @override
  void dispose() {
    _generation++;
    _cancelToken?.cancel('FurAffinity pools page closed.');
    super.dispose();
  }

  void _resetScan() {
    _pools.clear();
    _roots.clear();
    _folders.clear();
    _folderIds.clear();
    _details.clear();
    _scanned = 0;
    _failed = 0;
    _nextPage = 1;
    _pendingFavorites = const [];
    _favoriteIndex = 0;
    _chainPost = null;
    _chainWalked = {};
    _complete = false;
    _exhausted = false;
  }

  Future<T> _bounded<T>(
    Future<T> Function() request,
    DateTime deadline,
    CancelToken token,
  ) async {
    final Duration remaining = deadline.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      throw const _FurAffinityPoolScanPaused();
    }
    const Duration requestCap = Duration(seconds: 20);
    final bool budgetBound = remaining <= requestCap;
    final Duration cap = budgetBound ? remaining : requestCap;
    // Guard the underlying future so a completion after the
    // timeout is handled instead of surfacing as unhandled.
    final Future<({T? value, Object? error, StackTrace? stack})> guarded =
        Future<T>.sync(request).then(
          (value) => (value: value, error: null, stack: null),
          onError: (Object error, StackTrace stack) =>
              (value: null, error: error, stack: stack),
        );
    final ({T? value, Object? error, StackTrace? stack}) result = await guarded
        .timeout(
          cap,
          onTimeout: () {
            token.cancel('FurAffinity pool scan slice ended.');
            if (budgetBound) {
              throw const _FurAffinityPoolScanPaused();
            }
            throw TimeoutException(
              'FurAffinity did not answer within '
              '${requestCap.inSeconds} seconds.',
              requestCap,
            );
          },
        );
    if (result.error != null) {
      Error.throwWithStackTrace(result.error!, result.stack!);
    }
    return result.value as T;
  }

  Future<Post> _detail(
    int id,
    FurAffinityDetailLoader loader,
    DateTime deadline,
    CancelToken token,
  ) async {
    final Post? cached = _details[id];
    if (cached != null) return cached;
    final Post post = await _bounded(() => loader(id, token), deadline, token);
    _details[id] = post;
    return post;
  }

  bool _isSessionFailure(Object error) =>
      error is FurAffinityChallengeException ||
      error is FurAffinitySignedOutException ||
      error is FurAffinityClientClosedException;

  void _finishChain() {
    final Post root = _chainPost!;
    if (_roots.add(root.id)) _pools.add(root);
    _chainPost = null;
    _chainWalked = {};
    _scanned++;
    _favoriteIndex++;
  }

  Future<void> _startScan({bool restart = false}) async {
    if (_loading) return;
    if (restart) _resetScan();
    final int generation = ++_generation;
    final CancelToken token = CancelToken();
    _cancelToken = token;
    final Client? client =
        widget.favoritesLoader == null || widget.detailLoader == null
        ? context.read<Client>()
        : null;
    final FurAffinityFavoritesLoader favoritesLoader =
        widget.favoritesLoader ??
        (page, cancelToken) =>
            client!.posts.favorites(page: page, cancelToken: cancelToken);
    final FurAffinityDetailLoader detailLoader =
        widget.detailLoader ??
        (id, cancelToken) =>
            client!.posts.get(id: id, cancelToken: cancelToken);
    setState(() {
      _loading = true;
      _error = null;
      _paused = false;
      _stopped = false;
    });
    final DateTime deadline = DateTime.now().add(widget.scanBudget);
    // Stop/dispose bump the generation; a budget pause cancels
    // the token itself and must not read as stale.
    bool stale() => generation != _generation;
    try {
      while (!_complete) {
        if (stale()) return;
        if (!DateTime.now().isBefore(deadline)) {
          throw const _FurAffinityPoolScanPaused();
        }
        // Walk prev links to the true first page.
        if (_chainPost != null) {
          final int? parentId = _chainPost!.relationships.parentId;
          if (parentId == null ||
              _chainWalked.contains(parentId) ||
              _chainWalked.length >= 200) {
            setState(_finishChain);
            continue;
          }
          try {
            final Post prev = await _detail(
              parentId,
              detailLoader,
              deadline,
              token,
            );
            if (stale()) return;
            setState(() {
              _chainWalked.add(parentId);
              _chainPost = prev;
            });
          } on _FurAffinityPoolScanPaused {
            rethrow;
          } on Object catch (error) {
            if (_isSessionFailure(error)) rethrow;
            // Keep the earliest page reached as the pool root.
            _failed++;
            setState(_finishChain);
          }
          continue;
        }
        if (_favoriteIndex >= _pendingFavorites.length) {
          if (_nextPage > widget.maxFavoritesPages) {
            setState(() => _complete = true);
            break;
          }
          final List<Post> favorites = await _bounded(
            () => favoritesLoader(_nextPage, token),
            deadline,
            token,
          );
          if (stale()) return;
          if (favorites.isEmpty) {
            setState(() {
              _exhausted = true;
              _complete = true;
            });
            break;
          }
          setState(() {
            _pendingFavorites = favorites;
            _favoriteIndex = 0;
            _nextPage++;
          });
          continue;
        }
        final Post favorite = _pendingFavorites[_favoriteIndex];
        final Post post;
        try {
          post = await _detail(favorite.id, detailLoader, deadline, token);
        } on _FurAffinityPoolScanPaused {
          rethrow;
        } on Object catch (error) {
          if (_isSessionFailure(error)) rethrow;
          if (stale()) return;
          setState(() {
            _failed++;
            _scanned++;
            _favoriteIndex++;
          });
          continue;
        }
        if (stale()) return;
        for (final FurAffinityFolder folder in furAffinityFoldersForPost(
          post.id,
        )) {
          if (_folderIds.add(folder.id)) {
            _folders.add((folder: folder, cover: post));
          }
        }
        // Folder pools and prev/next series are different
        // groupings: a favorite can sit in a folder and in a
        // linked series at once, and both must be detected
        // (Okami, 2026-12-11: gating the chain walk on "no
        // folders" hid every series pool once folder
        // detection started working). A series whose root is
        // already listed is not walked again.
        final int? poolRoot = (post.pools?.isNotEmpty ?? false)
            ? post.pools!.first
            : null;
        final bool inChain =
            (poolRoot == null || !_roots.contains(poolRoot)) &&
            (poolRoot != null ||
                post.relationships.parentId != null ||
                post.relationships.children.isNotEmpty);
        if (!inChain) {
          setState(() {
            _scanned++;
            _favoriteIndex++;
          });
          continue;
        }
        setState(() {
          _chainPost = post;
          _chainWalked = {post.id};
        });
      }
      // A scan where every detail failed is an error, not an
      // honest empty result.
      if (_complete &&
          _pools.isEmpty &&
          _folders.isEmpty &&
          _scanned > 0 &&
          _failed >= _scanned) {
        _error =
            'FurAffinity favorites loaded, but none of the '
            '$_scanned submissions could be read.';
      }
    } on _FurAffinityPoolScanPaused {
      if (!stale()) _paused = true;
    } on Object catch (error) {
      if (!stale()) _error = error;
    } finally {
      if (generation == _generation && mounted) {
        setState(() => _loading = false);
      }
    }
  }

  void _stopScan() {
    _generation++;
    _cancelToken?.cancel('FurAffinity pool scan stopped.');
    setState(() {
      _loading = false;
      _stopped = true;
      _paused = false;
    });
  }

  String get _statusText {
    final String found =
        '${_pools.length + _folders.length} pool${_pools.length + _folders.length == 1 ? '' : 's'} found';
    if (_loading) {
      return 'Scanning FurAffinity favorites… $_scanned scanned, '
          '$found. Requests are paced for FurAffinity, so this '
          'can take a while.';
    }
    if (_error != null) {
      return 'Failed to load FurAffinity pools: $_error'
          '${_scanned > 0 ? ' ($_scanned scanned, $found so far.)' : ''}';
    }
    if (_paused) {
      return 'Scan paused so it does not load forever: '
          '$_scanned favorites scanned, $found so far. '
          'Continue scanning to check more favorites.';
    }
    if (_stopped) {
      return 'Scan stopped: $_scanned favorites scanned, '
          '$found so far. Continue scanning to check more '
          'favorites.';
    }
    if (_complete) {
      return 'Scan complete: $_scanned favorites scanned'
          '${_exhausted ? '' : ' (first ${widget.maxFavoritesPages} pages)'}, '
          '$found.'
          '${_failed > 0 ? ' $_failed submissions could not be read.' : ''}';
    }
    return 'FurAffinity pools from your favorites.';
  }

  Widget _statusBar(BuildContext context) {
    final List<Widget> actions = [
      if (_loading)
        TextButton(onPressed: _stopScan, child: Text(context.tr('Stop')))
      else if (_error != null)
        TextButton(
          onPressed: () => _startScan(),
          child: Text(context.tr('Try again')),
        )
      else if (_paused || _stopped)
        TextButton(
          onPressed: () => _startScan(),
          child: Text(context.tr('Continue scanning')),
        )
      else if (_complete)
        TextButton(
          onPressed: () => _startScan(restart: true),
          child: Text(context.tr('Scan again')),
        ),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              if (_loading) ...[
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(child: Text(_statusText)),
              ...actions,
            ],
          ),
        ),
      ),
    );
  }

  Widget _emptyBody() {
    if (_loading) {
      return const Center(child: HexagonalLoadingIndicator());
    }
    final String message;
    if (_error != null) {
      message = 'No FurAffinity pools loaded yet. Use Try again above.';
    } else if (_paused || _stopped) {
      message =
          'No pools found yet in the $_scanned '
          'favorites scanned. Continue scanning to check more.';
    } else {
      message =
          'No pools found in the '
          '$_scanned favorites scanned'
          '${_exhausted ? '' : ' (first ${widget.maxFavoritesPages} pages)'}. '
          'Favorite a comic page and its parent/children '
          'or folder pool appears here; every post detail '
          'also links its Pool.';
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(message, textAlign: TextAlign.center),
      ),
    );
  }

  Widget _poolGrid() {
    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: customGridDelegate(context),
      itemCount: _folders.length + _pools.length,
      itemBuilder: (context, i) {
        if (i < _folders.length) {
          final ({FurAffinityFolder folder, Post cover}) entry = _folders[i];
          final FurAffinityFolder folder = entry.folder;
          final Post cover = entry.cover;
          return Card(
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => preserveClientRoute(
                    context,
                    FurAffinityFolderPoolPage(folder: folder),
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        MediaKindOverlay(
                          kind: postMediaKind(cover),
                          child: cover.preview == null
                              ? const Center(child: Icon(Icons.folder_outlined))
                              // §709: sprite-crop aware.
                              : MediaThumbImage(
                                  url: cover.preview!,
                                  errorIcon: Icons.folder_outlined,
                                ),
                        ),
                        Positioned(
                          top: 4,
                          left: 4,
                          child: PoolSubscribeBubble(
                            host: context.read<Client>().identity.host,
                            poolKey: folder.poolKey,
                            title: folder.title,
                            artist: folder.username,
                            cover: cover.preview,
                            coverExt: cover.ext,
                            count: folder.count,
                            url: folder.url,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          folder.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          folder.count == null
                              ? 'Folder · ${folder.username}'
                              : 'Folder · ${folder.count} pages · '
                                    '${folder.username}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        final Post post = _pools[i - _folders.length];
        final int root =
            post.pools?.firstOrNull ?? post.relationships.parentId ?? post.id;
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
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      MediaKindOverlay(
                        kind: postMediaKind(post),
                        child: post.preview == null
                            ? const Center(child: Icon(Icons.auto_stories))
                            // §709: sprite-crop aware.
                            : MediaThumbImage(
                                url: post.preview!,
                                errorIcon: Icons.auto_stories,
                              ),
                      ),
                      Positioned(
                        top: 4,
                        left: 4,
                        child: PoolSubscribeBubble(
                          host: context.read<Client>().identity.host,
                          poolKey: 'parent:$root',
                          title: title.isEmpty ? 'FurAffinity pool' : title,
                          artist: post.uploaderName,
                          cover: post.preview,
                          coverExt: post.ext,
                          url: 'https://www.furaffinity.net/view/$root/',
                        ),
                      ),
                    ],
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
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _statusBar(context),
        Expanded(
          child: _pools.isEmpty && _folders.isEmpty
              ? _emptyBody()
              : _poolGrid(),
        ),
      ],
    );
  }
}

/// Loads one FurAffinity folder pool for
/// [FurAffinityFolderPoolPage].
typedef FurAffinityFolderLoader =
    Future<({FurAffinityFolder folder, List<Post> posts})> Function(
      FurAffinityFolder folder,
      CancelToken cancelToken,
    );

/// A FurAffinity folder as a synthetic pool: pages in chapter
/// order (the folder lists newest first), reader/grid toggle,
/// selectable artist, About with local Subscribe + NSFW/AI
/// marks + Send to Comics.
class FurAffinityFolderPoolPage extends StatefulWidget {
  const FurAffinityFolderPoolPage({
    super.key,
    required this.folder,
    this.loader,
    this.loadTimeout = const Duration(seconds: 90),
  });

  final FurAffinityFolder folder;
  final FurAffinityFolderLoader? loader;
  final Duration loadTimeout;

  @override
  State<FurAffinityFolderPoolPage> createState() =>
      _FurAffinityFolderPoolPageState();
}

class _FurAffinityFolderPoolPageState extends State<FurAffinityFolderPoolPage> {
  late FurAffinityFolder _folder = widget.folder;
  List<Post>? _posts;
  Object? _error;
  ComicViewMode _mode = ComicViewMode.vertical;

  Future<void> _loadMode() async {
    final ComicViewMode mode = await loadComicViewMode();
    if (mounted) setState(() => _mode = mode);
  }

  void _setMode(ComicViewMode mode) {
    setState(() => _mode = mode);
    saveComicViewMode(mode);
  }

  bool _started = false;
  CancelToken? _cancelToken;
  int _generation = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _loadMode();
    if (_started) return;
    _started = true;
    _load();
  }

  @override
  void dispose() {
    _generation++;
    _cancelToken?.cancel('Folder pool reader closed.');
    super.dispose();
  }

  Future<void> _load() async {
    final int generation = ++_generation;
    final CancelToken token = CancelToken();
    _cancelToken = token;
    setState(() {
      _posts = null;
      _error = null;
    });
    try {
      final FurAffinityFolderLoader loader =
          widget.loader ??
          (folder, cancelToken) => context
              .read<Client>()
              .posts
              .furAffinityFolderPool(folder: folder, cancelToken: cancelToken);
      final ({FurAffinityFolder folder, List<Post> posts}) result =
          await loader(widget.folder, token).timeout(
            widget.loadTimeout,
            onTimeout: () {
              token.cancel('Folder pool load timed out.');
              throw TimeoutException(
                'FurAffinity did not answer within '
                '${widget.loadTimeout.inSeconds} seconds.',
              );
            },
          );
      if (!mounted || generation != _generation) return;
      setState(() {
        _folder = result.folder;
        _posts = result.posts;
      });
    } on Object catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() => _error = error);
    }
  }

  void _openArtist() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => preserveClientRoute(
          context,
          PostsPage(params: PostParams(tags: 'uploader:${_folder.username}')),
        ),
      ),
    );
  }

  Widget _header() {
    return ListTile(
      leading: const Icon(Icons.folder_outlined),
      title: Text(_folder.title),
      subtitle: Text(
        [
          _folder.username,
          if (_posts != null) '${_posts!.length} pages',
          if (_folder.description.isNotEmpty) _folder.description,
        ].join(' · '),
      ),
      trailing: const Icon(Icons.arrow_right),
      onTap: _openArtist,
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<Post>? posts = _posts;
    return Scaffold(
      appBar: DefaultAppBar(
        title: Text(_folder.title),
        actions: [
          ComicViewModeMenuButton(mode: _mode, onChanged: _setMode),
          IconButton(
            icon: const Icon(Icons.info_outline),
            tooltip: context.tr('About'),
            onPressed: () => showSyntheticPoolAbout(
              context: context,
              title: _folder.title,
              description: _folder.description,
              shareUrl: _folder.url,
              poolKey: _folder.poolKey,
              artist: _folder.username,
              cover: posts?.firstOrNull?.preview,
              count: posts?.length ?? _folder.count,
              pages: posts,
            ),
          ),
        ],
      ),
      body: _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      context.tr(
                        'Could not load this FurAffinity folder pool: $_error',
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  FilledButton.tonal(
                    onPressed: _load,
                    child: Text(context.tr('Retry')),
                  ),
                ],
              ),
            )
          : posts == null
          ? const Center(child: HexagonalLoadingIndicator())
          : Column(
              children: [
                _header(),
                const Divider(height: 1),
                Expanded(
                  child: posts.isEmpty
                      ? Center(child: Text(context.tr('This folder is empty.')))
                      : Column(
                          children: [
                            Expanded(
                              child: PoolPostsView(
                                posts: posts,
                                mode: _mode,
                                onTapPost: (i) => pushPostListDetailGallery(
                                  context,
                                  posts: posts,
                                  initialIndex: i,
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ],
            ),
    );
  }
}
