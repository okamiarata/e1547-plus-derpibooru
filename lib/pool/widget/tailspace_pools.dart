import 'dart:async';

import 'package:e1547/client/client.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Synthesize a Pool from a Tailspace comic card post.
Pool tailspacePoolFromPost(Post post) {
  final String title = post.description.split('\n').first.trim();
  final int parsed =
      int.tryParse(
        RegExp(r'(\d+)\s+pages').firstMatch(post.description)?.group(1) ?? '',
      ) ??
      0;
  final int pages = parsed > post.relationships.children.length
      ? parsed
      : post.relationships.children.length;
  // From a page child (feed Open post), the pool is the
  // comic parent, never the child page id: the reader
  // queries `parent:<pool.id>`, and `parent:<child id>`
  // answered "No posts" for a 161-page comic (phone
  // evidence 2026-12-10, captures 1000115326/1000115327).
  final int comicId =
      post.relationships.parentId ??
      (post.pools?.isNotEmpty ?? false ? post.pools!.first : post.id);
  return Pool(
    id: comicId,
    name: title.isEmpty ? 'Tailspace comic $comicId' : title,
    createdAt: post.createdAt,
    updatedAt: post.updatedAt ?? post.createdAt,
    description: post.uploaderName ?? '',
    postIds: [comicId],
    postCount: pages,
    active: true,
  );
}

/// Tailspace Pools: each comic is a pool, and each artist
/// collection (folder) is a pool too (Okami, 2026-12-11).
/// Search by tags and artist selection reuse the existing
/// Tailspace browse/artist translation; results are comics
/// and detected collections, never pages.
class TailspacePoolsPage extends StatefulWidget {
  const TailspacePoolsPage({super.key, this.initialQuery = ''});

  final String initialQuery;

  @override
  State<TailspacePoolsPage> createState() => _TailspacePoolsPageState();
}

class _TailspacePoolsPageState extends State<TailspacePoolsPage> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialQuery,
  );
  List<Post> _posts = const [];
  List<TailspaceCollectionPool> _collections = const [];
  bool _loading = true;
  String? _error;
  int _page = 1;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  /// Detected collections matching the current search: an
  /// `artist:`/`user:` search keeps that artist's
  /// collections, plain words match title/artist, empty
  /// keeps all detected.
  List<TailspaceCollectionPool> _matchingCollections() {
    final String query = _controller.text.trim().toLowerCase();
    final List<TailspaceCollectionPool> all =
        tailspaceDetectedCollectionPools();
    if (query.isEmpty) return all;
    final RegExpMatch? artist = RegExp(
      r'(?:artist|user|uploader):([^\s]+)',
    ).firstMatch(query);
    if (artist != null) {
      final String name = artist.group(1)!.replaceAll('_', ' ');
      return all.where((pool) => pool.artist.toLowerCase() == name).toList();
    }
    return all
        .where(
          (pool) =>
              pool.title.toLowerCase().contains(query) ||
              pool.artist.toLowerCase().contains(query),
        )
        .toList();
  }

  Future<void> _load({bool reset = false}) async {
    setState(() {
      _loading = true;
      _error = null;
      if (reset) _page = 1;
    });
    try {
      final List<Post> allPosts = await context.read<Client>().posts.page(
        page: _page,
        query: {'tags': _controller.text.trim()},
      );
      final List<Post> posts = allPosts
          .where(
            (post) => post.sources.any((s) => s.contains('tailspace.com/c/')),
          )
          .toList();
      if (!mounted) return;
      setState(() {
        _posts = reset ? posts : [..._posts, ...posts];
        // The search read may have detected collections on
        // the artist page; they belong in Pools too.
        _collections = _matchingCollections();
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  Widget _collectionCard(TailspaceCollectionPool pool) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => preserveClientRoute(
              context,
              TailspaceCollectionPoolPage(pool: pool),
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: pool.cover == null
                  ? const Center(child: Icon(Icons.folder_outlined))
                  : Image.network(
                      pool.cover!,
                      fit: BoxFit.cover,
                      width: double.infinity,
                      headers: mediaHttpHeaders(pool.cover!),
                      errorBuilder: (_, _, _) =>
                          const Center(child: Icon(Icons.folder_outlined)),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    pool.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  InkWell(
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => preserveClientRoute(
                          context,
                          TailspacePoolsPage(
                            initialQuery: 'artist:${pool.artist}',
                          ),
                        ),
                      ),
                    ),
                    child: Text(
                      pool.artist,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                  Text(
                    pool.count == null
                        ? 'Collection pool'
                        : 'Collection pool · ${pool.count} posts',
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const DefaultAppBar(title: Text('Pools')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    decoration: const InputDecoration(
                      labelText: 'Search pools by tags',
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _load(reset: true),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.search),
                  tooltip: 'Search',
                  onPressed: () => _load(reset: true),
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading && _posts.isEmpty
                ? const Center(child: HexagonalLoadingIndicator())
                : _error != null
                ? Center(child: Text(_error!))
                : _posts.isEmpty && _collections.isEmpty
                ? const Center(child: Text('No pools found'))
                : GridView.builder(
                    padding: const EdgeInsets.all(12),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 220,
                          childAspectRatio: 0.72,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                        ),
                    itemCount: _collections.length + _posts.length + 1,
                    itemBuilder: (context, index) {
                      if (index < _collections.length) {
                        return _collectionCard(_collections[index]);
                      }
                      index -= _collections.length;
                      if (index == _posts.length) {
                        return Center(
                          child: TextButton(
                            onPressed: _loading
                                ? null
                                : () {
                                    _page++;
                                    _load();
                                  },
                            child: const Text('Load more'),
                          ),
                        );
                      }
                      final Post post = _posts[index];
                      final Pool pool = tailspacePoolFromPost(post);
                      return Card(
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => preserveClientRoute(
                                context,
                                TailspacePoolReaderPage(
                                  pool: pool,
                                  cover: post.preview,
                                  url: post.sources.firstOrNull,
                                ),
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
                                      ? const Center(
                                          child: Icon(Icons.auto_stories),
                                        )
                                      : Image.network(
                                          post.preview!,
                                          fit: BoxFit.cover,
                                          width: double.infinity,
                                          errorBuilder: (_, _, _) =>
                                              const Center(
                                                child: Icon(Icons.broken_image),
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
                                      pool.name,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    if (post.uploaderName != null)
                                      InkWell(
                                        onTap: () => Navigator.of(context).push(
                                          MaterialPageRoute(
                                            builder: (context) =>
                                                TailspacePoolsPage(
                                                  initialQuery:
                                                      'artist:${post.uploaderName}',
                                                ),
                                          ),
                                        ),
                                        child: Text(
                                          post.uploaderName!,
                                          style: TextStyle(
                                            color: Theme.of(
                                              context,
                                            ).colorScheme.primary,
                                          ),
                                        ),
                                      ),
                                    Text(
                                      pool.postCount > 0
                                          ? '${pool.postCount} pages'
                                          : 'Pages',
                                    ),
                                  ],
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

/// Pool reader for one Tailspace comic: pages in order, with
/// the same PoolReaderSwitch (reader/grid) as Derpibooru.
class TailspacePoolReaderPage extends StatelessWidget {
  const TailspacePoolReaderPage({
    super.key,
    required this.pool,
    this.cover,
    this.url,
  });

  final Pool pool;
  final String? cover;
  final String? url;

  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    return FilterControllerProvider(
      create: (_) => PostFilter(client),
      keys: (_) => [client],
      child: ChangeNotifierProvider(
        create: (_) => PostParamsController(
          initial: PostParams(tags: 'parent:${pool.id}'),
          canSearch: false,
        ),
        child: ChangeNotifierProvider(
          create: (_) => PostDisplayController(PostDisplayType.comic),
          child: PostPageQueryBuilder(
            builder: (context, state, query) => AdaptiveScaffold(
              appBar: DefaultAppBar(
                title: Text(pool.name),
                actions: [
                  IconButton(
                    icon: const Icon(Icons.info_outline),
                    tooltip: 'About',
                    onPressed: () => showSyntheticPoolAbout(
                      context: context,
                      title: pool.name,
                      description: pool.description,
                      shareUrl: url ?? tailspaceComicUrl(pool.name),
                      poolKey: 'tailspace:${pool.id}',
                      artist: pool.description.isEmpty
                          ? null
                          : pool.description,
                      cover: cover,
                      count: pool.postCount > 0 ? pool.postCount : null,
                      pages: state.data?.pages.expand((p) => p).toList(),
                    ),
                  ),
                  const ContextDrawerButton(),
                ],
              ),
              endDrawer: ContextDrawer(
                title: const Text('Pool'),
                children: [
                  const PoolReaderSwitch(),
                  if (pool.description.isNotEmpty)
                    ListTile(
                      leading: const Icon(Icons.person),
                      title: Text(pool.description),
                      subtitle: const Text('Artist pools'),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (context) => TailspacePoolsPage(
                            initialQuery: 'artist:${pool.description}',
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              body: LimitedWidthLayout(
                child: ListenableBuilder(
                  listenable: context.watch<Settings>().tileSize,
                  builder: (context, child) => TileLayout(
                    tileSize: context.watch<Settings>().tileSize.value,
                    child: const PostList(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pool reader for one Tailspace collection: its posts in
/// served order through the verified artist-gallery query,
/// with About (Subscribe, NSFW/AI marks, Send to Comics)
/// and the artist selectable to their pools.
class TailspaceCollectionPoolPage extends StatelessWidget {
  const TailspaceCollectionPoolPage({super.key, required this.pool});

  final TailspaceCollectionPool pool;

  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    return FilterControllerProvider(
      create: (_) => PostFilter(client),
      keys: (_) => [client],
      child: ChangeNotifierProvider(
        create: (_) => PostParamsController(
          initial: PostParams(
            tags: 'user:${pool.artist} collection:${pool.collectionId}',
          ),
          canSearch: false,
        ),
        child: ChangeNotifierProvider(
          create: (_) => PostDisplayController(PostDisplayType.comic),
          child: PostPageQueryBuilder(
            builder: (context, state, query) => AdaptiveScaffold(
              appBar: DefaultAppBar(
                title: Text(pool.title),
                actions: [
                  IconButton(
                    icon: const Icon(Icons.info_outline),
                    tooltip: 'About',
                    onPressed: () => showSyntheticPoolAbout(
                      context: context,
                      title: pool.title,
                      shareUrl: pool.url,
                      poolKey: pool.poolKey,
                      artist: pool.artist,
                      cover: pool.cover,
                      count: pool.count,
                      pages: state.data?.pages.expand((p) => p).toList(),
                    ),
                  ),
                  const ContextDrawerButton(),
                ],
              ),
              endDrawer: ContextDrawer(
                title: const Text('Pool'),
                children: [
                  const PoolReaderSwitch(),
                  ListTile(
                    leading: const Icon(Icons.person),
                    title: Text(pool.artist),
                    subtitle: const Text('Artist pools'),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => preserveClientRoute(
                          context,
                          TailspacePoolsPage(
                            initialQuery: 'artist:${pool.artist}',
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              body: LimitedWidthLayout(
                child: ListenableBuilder(
                  listenable: context.watch<Settings>().tileSize,
                  builder: (context, child) => TileLayout(
                    tileSize: context.watch<Settings>().tileSize.value,
                    child: const PostList(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Loads one post of a synthetic chain pool.
typedef SyntheticChainLoader =
    Future<Post> Function(int id, CancelToken cancelToken);

/// Synthetic pool reader for parent/children chains without a
/// server pool object (FurAffinity prev/next): follows the
/// children chain sequentially, grid/reader toggle, About with
/// local Subscribe + NSFW/AI marks. Parent/Children stay on
/// the post detail; this is the Pool view.
///
/// Each page is a paced FurAffinity detail fetch, so a long
/// chain can take minutes: pages appear as they load, the load
/// pauses after a bounded slice with Continue, Stop cancels,
/// and a failed page ends in the pages so far plus Try again —
/// never a bare spinner (phone evidence 2026-12-09).
class SyntheticChainPoolPage extends StatefulWidget {
  const SyntheticChainPoolPage({
    super.key,
    required this.title,
    required this.rootId,
    required this.poolKey,
    this.shareUrl,
    this.loadBudget = const Duration(seconds: 45),
    this.loader,
  });
  final String title;
  final int rootId;
  final String poolKey;
  final String? shareUrl;

  /// How long one load slice may run before pausing with the
  /// pages loaded so far and a Continue action.
  final Duration loadBudget;
  final SyntheticChainLoader? loader;
  @override
  State<SyntheticChainPoolPage> createState() => _SyntheticChainPoolPageState();
}

class _SyntheticChainPoolPageState extends State<SyntheticChainPoolPage> {
  final List<Post> _posts = [];
  final Set<int> _seen = {};
  int? _next;
  bool _started = false;
  bool _loading = false;
  bool _complete = false;
  bool _paused = false;
  bool _stopped = false;
  Object? _error;
  bool _reader = true;
  CancelToken? _cancelToken;
  int _generation = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _next = widget.rootId;
    _load();
  }

  @override
  void dispose() {
    _generation++;
    _cancelToken?.cancel('Pool reader closed.');
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading || _complete) return;
    final int generation = ++_generation;
    final CancelToken token = CancelToken();
    _cancelToken = token;
    final Client? client = widget.loader == null
        ? context.read<Client>()
        : null;
    final SyntheticChainLoader loader =
        widget.loader ??
        (id, cancelToken) async {
          // Reuse a full detail already in cache instead of a
          // paced refetch; list partials still need the detail
          // for the next link.
          final Post? cached = client!.posts.postCache.get(id);
          if (cached != null && !isFurAffinityPartialPost(cached)) {
            return cached;
          }
          final Post post = await client.posts.get(
            id: id,
            cancelToken: cancelToken,
          );
          client.posts.postCache.set(post);
          return post;
        };
    setState(() {
      _loading = true;
      _error = null;
      _paused = false;
      _stopped = false;
    });
    final DateTime deadline = DateTime.now().add(widget.loadBudget);
    bool stale() => generation != _generation;
    try {
      // Folder shortcut: when the root submission belongs to a
      // FurAffinity folder, one folder page (72 submissions)
      // replaces dozens of paced detail fetches.
      if (widget.loader == null && _posts.isEmpty) {
        final FurAffinityFolder? folder = furAffinityFoldersForPost(
          widget.rootId,
        ).firstOrNull;
        if (folder != null &&
            client != null &&
            isFurAffinityHost(client.host)) {
          final result = await client.posts
              .furAffinityFolderPool(folder: folder, cancelToken: token)
              .timeout(
                widget.loadBudget,
                onTimeout: () {
                  token.cancel('Pool load slice ended.');
                  throw TimeoutException('paused');
                },
              );
          if (stale()) return;
          setState(() {
            _posts.addAll(result.posts);
            _next = null;
            _complete = true;
          });
          return;
        }
      }
      while (_next != null && _posts.length < 200) {
        if (stale()) return;
        if (!_seen.add(_next!)) {
          _next = null;
          break;
        }
        final Duration remaining = deadline.difference(DateTime.now());
        if (remaining <= Duration.zero) {
          _seen.remove(_next);
          _paused = true;
          return;
        }
        const Duration requestCap = Duration(seconds: 20);
        final bool budgetBound = remaining <= requestCap;
        final int id = _next!;
        final Post post;
        try {
          post = await loader(id, token).timeout(
            budgetBound ? remaining : requestCap,
            onTimeout: () {
              token.cancel('Pool load slice ended.');
              throw TimeoutException(
                budgetBound
                    ? 'paused'
                    : 'The source did not answer within '
                          '${requestCap.inSeconds} seconds.',
              );
            },
          );
        } on TimeoutException {
          _seen.remove(id);
          if (budgetBound) {
            _paused = true;
            return;
          }
          rethrow;
        }
        if (stale()) return;
        setState(() {
          _posts.add(post);
          _next = post.relationships.children.firstOrNull;
        });
      }
      _complete = true;
    } on TimeoutException catch (error) {
      if (!stale()) {
        if (error.message == 'paused') {
          _paused = true;
        } else {
          _error = error;
        }
      }
    } on Object catch (error) {
      if (!stale()) _error = error;
    } finally {
      if (generation == _generation && mounted) {
        setState(() => _loading = false);
      }
    }
  }

  void _stop() {
    _generation++;
    _cancelToken?.cancel('Pool load stopped.');
    setState(() {
      _loading = false;
      _stopped = true;
      _paused = false;
    });
  }

  Widget _statusBar() {
    final String text;
    final List<Widget> actions = [];
    if (_loading) {
      text =
          'Loading pool… ${_posts.length} page'
          '${_posts.length == 1 ? '' : 's'} loaded. Requests are '
          'paced for the source, so a long pool can take a while.';
      actions.add(TextButton(onPressed: _stop, child: const Text('Stop')));
    } else if (_error != null) {
      text =
          'Could not load this pool: $_error '
          '(${_posts.length} pages loaded so far.)';
      actions.add(TextButton(onPressed: _load, child: const Text('Try again')));
    } else if (_paused || _stopped) {
      text =
          'Pool load ${_paused ? 'paused' : 'stopped'}: '
          '${_posts.length} pages loaded so far.';
      actions.add(
        TextButton(onPressed: _load, child: const Text('Continue loading')),
      );
    } else {
      return const SizedBox.shrink();
    }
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
              Expanded(child: Text(text)),
              ...actions,
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<Post> posts = _posts;
    return Scaffold(
      appBar: DefaultAppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
            icon: const Icon(Icons.info_outline),
            tooltip: 'About',
            onPressed: () => showSyntheticPoolAbout(
              context: context,
              title: widget.title,
              shareUrl: widget.shareUrl,
              poolKey: widget.poolKey,
              cover: posts.firstOrNull?.preview,
              count: posts.isEmpty ? null : posts.length,
              pages: posts.isEmpty ? null : posts,
            ),
          ),
          IconButton(
            icon: Icon(_reader ? Icons.grid_view : Icons.auto_stories),
            tooltip: _reader ? 'Grid' : 'Pool reader',
            onPressed: () => setState(() => _reader = !_reader),
          ),
        ],
      ),
      body: Column(
        children: [
          _statusBar(),
          Expanded(
            child: posts.isEmpty
                ? _loading
                      ? const Center(child: HexagonalLoadingIndicator())
                      : Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              _error == null
                                  ? 'No pages loaded yet.'
                                  : 'No pages could be loaded. '
                                        'Use Try again above.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                : _reader
                ? ListView.builder(
                    itemCount: posts.length,
                    itemBuilder: (context, i) {
                      final String? url =
                          posts[i].sample ?? posts[i].file ?? posts[i].preview;
                      if (url == null) {
                        return ListTile(
                          leading: Icon(mediaKindIcon(postMediaKind(posts[i]))),
                          title: Text(posts[i].description),
                          onTap: () => pushPostListDetailGallery(
                            context,
                            posts: posts,
                            initialIndex: i,
                          ),
                        );
                      }
                      return InkWell(
                        onTap: () => pushPostListDetailGallery(
                          context,
                          posts: posts,
                          initialIndex: i,
                        ),
                        child: MediaKindOverlay(
                          kind: postMediaKind(posts[i]),
                          prominentVideo: true,
                          child: Image.network(
                            url,
                            fit: BoxFit.contain,
                            headers: mediaHttpHeaders(url),
                            errorBuilder: (_, _, _) => Icon(
                              mediaKindIcon(postMediaKind(posts[i])),
                              size: 64,
                            ),
                          ),
                        ),
                      );
                    },
                  )
                : GridView.builder(
                    padding: const EdgeInsets.all(12),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 220,
                          childAspectRatio: 0.8,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                        ),
                    itemCount: posts.length,
                    itemBuilder: (context, i) => posts[i].preview == null
                        ? Card(
                            child: Icon(mediaKindIcon(postMediaKind(posts[i]))),
                          )
                        : InkWell(
                            onTap: () => pushPostListDetailGallery(
                              context,
                              posts: posts,
                              initialIndex: i,
                            ),
                            child: MediaKindOverlay(
                              kind: postMediaKind(posts[i]),
                              child: Image.network(
                                posts[i].preview!,
                                fit: BoxFit.cover,
                                headers: mediaHttpHeaders(posts[i].preview!),
                                errorBuilder: (_, _, _) => Icon(
                                  mediaKindIcon(postMediaKind(posts[i])),
                                ),
                              ),
                            ),
                          ),
                  ),
          ),
        ],
      ),
    );
  }
}
