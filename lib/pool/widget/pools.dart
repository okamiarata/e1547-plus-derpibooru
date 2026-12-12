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
    if (isYerfHost(client.host)) {
      // Yerf has no pools: each artist's posts are a
      // synthetic pool (Okami, 2026-12-09).
      return AdaptiveScaffold(
        appBar: const DefaultAppBar(
          title: Text('Pools'),
          actions: [ContextDrawerButton()],
        ),
        drawer: const RouterDrawer(),
        body: LimitedWidthLayout(child: const YerfPoolsPage()),
      );
    }
    if (isTailspaceHost(client.host)) {
      return const TailspacePoolsPage();
    }
    if (isPixivHost(client.host)) {
      // Pixiv Collections are synthetic pools: the Pools page
      // is the Collections index (/collections).
      return AdaptiveScaffold(
        appBar: const DefaultAppBar(
          title: Text('Pools'),
          actions: [ContextDrawerButton()],
        ),
        drawer: const RouterDrawer(),
        body: LimitedWidthLayout(child: const PixivCollectionsPage()),
      );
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
        body: LimitedWidthLayout(
          child: FurAffinityPoolsPage(
            key: ValueKey(
              '${client.identity.host}|${client.identity.username}',
            ),
          ),
        ),
      );
    }
    if (isWildDreamHost(client.host)) {
      // WildDream Collection (Comic) folders are its pools.
      return AdaptiveScaffold(
        appBar: const DefaultAppBar(
          title: Text('Pools'),
          actions: [ContextDrawerButton()],
        ),
        drawer: const RouterDrawer(),
        body: LimitedWidthLayout(child: const WildDreamPoolsPage()),
      );
    }
    if (isFListHost(client.host)) {
      // F-List has no pools: the images linked to a
      // character are that character's pool (Okami,
      // 2026-12-11, e.g. Nick's images).
      return AdaptiveScaffold(
        appBar: const DefaultAppBar(
          title: Text('Pools'),
          actions: [ContextDrawerButton()],
        ),
        drawer: const RouterDrawer(),
        body: LimitedWidthLayout(child: const FListPoolsPage()),
      );
    }
    if (isSoFurryHost(client.host)) {
      // SoFurry author folders are synthetic pools: the Pools
      // page lists the account's own folders (guest sees the
      // honest sign-in/search message).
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
    final String? noPoolsMessage = isRedditHost(client.host)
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
        : isBoothHost(client.host)
        ? 'BOOTH pools are multi-image items: open one in '
              'the gallery and its images are the pool. '
              'Creator shops are in the gallery (user:<shop>).'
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
        TextButton(onPressed: _stopScan, child: const Text('Stop'))
      else if (_error != null)
        TextButton(
          onPressed: () => _startScan(),
          child: const Text('Try again'),
        )
      else if (_paused || _stopped)
        TextButton(
          onPressed: () => _startScan(),
          child: const Text('Continue scanning'),
        )
      else if (_complete)
        TextButton(
          onPressed: () => _startScan(restart: true),
          child: const Text('Scan again'),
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
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 220,
        childAspectRatio: 0.72,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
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
                    child: MediaKindOverlay(
                      kind: postMediaKind(cover),
                      child: cover.preview == null
                          ? const Center(child: Icon(Icons.folder_outlined))
                          : Image.network(
                              cover.preview!,
                              fit: BoxFit.cover,
                              width: double.infinity,
                              headers: mediaHttpHeaders(cover.preview!),
                              errorBuilder: (context, error, stack) =>
                                  const Center(
                                    child: Icon(Icons.folder_outlined),
                                  ),
                            ),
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
                  child: MediaKindOverlay(
                    kind: postMediaKind(post),
                    child: post.preview == null
                        ? const Center(child: Icon(Icons.auto_stories))
                        : Image.network(
                            post.preview!,
                            fit: BoxFit.cover,
                            width: double.infinity,
                            errorBuilder: (context, error, stack) =>
                                const Center(child: Icon(Icons.auto_stories)),
                          ),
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
  bool _reader = true;
  bool _started = false;
  CancelToken? _cancelToken;
  int _generation = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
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
          IconButton(
            icon: const Icon(Icons.info_outline),
            tooltip: 'About',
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
          IconButton(
            icon: Icon(_reader ? Icons.grid_view : Icons.auto_stories),
            tooltip: _reader ? 'Grid' : 'Pool reader',
            onPressed: () => setState(() => _reader = !_reader),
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
                      'Could not load this FurAffinity folder pool: '
                      '$_error',
                      textAlign: TextAlign.center,
                    ),
                  ),
                  FilledButton.tonal(
                    onPressed: _load,
                    child: const Text('Retry'),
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
                      ? const Center(child: Text('This folder is empty.'))
                      : _reader
                      ? ListView.builder(
                          itemCount: posts.length,
                          itemBuilder: (context, i) {
                            final Post post = posts[i];
                            final String? url = post.preview ?? post.sample;
                            return InkWell(
                              onTap: () => pushPostListDetailGallery(
                                context,
                                posts: posts,
                                initialIndex: i,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (url != null)
                                    MediaKindOverlay(
                                      kind: postMediaKind(post),
                                      prominentVideo: true,
                                      child: Image.network(
                                        url,
                                        fit: BoxFit.contain,
                                        headers: mediaHttpHeaders(url),
                                        errorBuilder: (_, _, _) => Icon(
                                          mediaKindIcon(postMediaKind(post)),
                                          size: 64,
                                        ),
                                      ),
                                    )
                                  else
                                    Icon(
                                      mediaKindIcon(postMediaKind(post)),
                                      size: 64,
                                    ),
                                  Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Text(
                                      post.description.split('\n').first,
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        )
                      : GridView.builder(
                          padding: const EdgeInsets.all(12),
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 220,
                                childAspectRatio: 0.72,
                                crossAxisSpacing: 12,
                                mainAxisSpacing: 12,
                              ),
                          itemCount: posts.length,
                          itemBuilder: (context, i) {
                            final Post post = posts[i];
                            return Card(
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () => pushPostListDetailGallery(
                                  context,
                                  posts: posts,
                                  initialIndex: i,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: MediaKindOverlay(
                                        kind: postMediaKind(post),
                                        child: post.preview == null
                                            ? Center(
                                                child: Icon(
                                                  mediaKindIcon(
                                                    postMediaKind(post),
                                                  ),
                                                ),
                                              )
                                            : Image.network(
                                                post.preview!,
                                                fit: BoxFit.cover,
                                                width: double.infinity,
                                                headers: mediaHttpHeaders(
                                                  post.preview!,
                                                ),
                                                errorBuilder: (_, _, _) =>
                                                    Center(
                                                      child: Icon(
                                                        mediaKindIcon(
                                                          postMediaKind(post),
                                                        ),
                                                      ),
                                                    ),
                                              ),
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.all(8),
                                      child: Text(
                                        post.description.split('\n').first,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }
}
