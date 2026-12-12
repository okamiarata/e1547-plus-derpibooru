import 'dart:async';

import 'package:dio/dio.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';

/// Pixiv Pools: Collections are synthetic pools (Okami,
/// 2026-12-10). The Pools page is the Collections index
/// (`/collections`) read with the identity's session/guest
/// transport; each collection opens as a pool with the three reading modes
/// (grid expandable with View more, Read down, Sideways).
/// The page also carries the Tailspace pools search (Okami
/// 2026-12-11): search by tags, and the results are the
/// multi-page works — the manga and multi-image pools — never
/// single-image posts.
class PixivCollectionsPage extends StatefulWidget {
  const PixivCollectionsPage({super.key, this.initialQuery = ''});

  final String initialQuery;

  @override
  State<PixivCollectionsPage> createState() => _PixivCollectionsPageState();
}

class _PixivCollectionsPageState extends State<PixivCollectionsPage> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialQuery,
  );
  List<PixivCollectionEntry> _entries = const [];
  bool _loading = true;
  Object? _error;
  bool _started = false;

  List<Post> _results = const [];
  bool _searching = false;
  bool _searchLoading = false;
  String? _searchError;
  int _searchPage = 1;
  bool _searchExhausted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
    if (widget.initialQuery.trim().isNotEmpty) _search(reset: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final List<PixivCollectionEntry> entries = await fetchPixivCollections(
        context.read<Client>().dio,
      );
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _search({bool reset = false}) async {
    final String query = _controller.text.trim();
    if (query.isEmpty) {
      setState(() {
        _searching = false;
        _results = const [];
        _searchError = null;
      });
      return;
    }
    setState(() {
      _searching = true;
      _searchLoading = true;
      _searchError = null;
      if (reset) {
        _searchPage = 1;
        _searchExhausted = false;
        _results = const [];
      }
    });
    try {
      // §103: scan Gallery pages (all-types + manga legs)
      // until a full batch of pools lands or the search
      // runs dry — one filtered page is not a pools search.
      final Client client = context.read<Client>();
      List<Post> results = reset ? const [] : _results;
      final int target = results.length + 24;
      int pageNumber = _searchPage;
      bool exhausted = false;
      for (int scanned = 0; scanned < 5; scanned++) {
        bool anyPosts = false;
        for (final String leg in pixivPoolSearchQueries(query)) {
          final List<Post> page = await client.posts.page(
            page: pageNumber,
            query: {'tags': leg},
          );
          if (page.isNotEmpty) anyPosts = true;
          results = pixivPoolSearchMerge(results, page);
        }
        pageNumber++;
        if (!anyPosts) {
          exhausted = true;
          break;
        }
        if (results.length >= target) break;
      }
      if (!mounted) return;
      setState(() {
        _results = results;
        _searchPage = pageNumber;
        _searchExhausted = exhausted;
        _searchLoading = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _searchLoading = false;
        _searchError = '$error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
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
                  onSubmitted: (_) => _search(reset: true),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.search),
                tooltip: 'Search',
                onPressed: () => _search(reset: true),
              ),
            ],
          ),
        ),
        Expanded(child: _searching ? _searchBody() : _indexBody()),
      ],
    );
  }

  Widget _indexBody() {
    if (_loading && _entries.isEmpty) {
      return const Center(child: HexagonalLoadingIndicator());
    }
    if (_error != null && _entries.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Failed to load Pixiv Collections: $_error',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              FilledButton(onPressed: _load, child: const Text('Try again')),
            ],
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
      itemCount: _entries.length,
      itemBuilder: (context, index) {
        final PixivCollectionEntry entry = _entries[index];
        return Card(
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => preserveClientRoute(
                  context,
                  PixivCollectionPoolPage(
                    collectionId: entry.id,
                    title: entry.title,
                    cover: entry.cover,
                  ),
                ),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: entry.cover == null
                      ? const Center(child: Icon(Icons.collections_bookmark))
                      : Image.network(
                          entry.cover!,
                          fit: BoxFit.cover,
                          width: double.infinity,
                          headers: mediaHttpHeaders(entry.cover!),
                          errorBuilder: (_, _, _) =>
                              const Center(child: Icon(Icons.broken_image)),
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    entry.title,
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

  Widget _searchBody() {
    if (_searchLoading && _results.isEmpty) {
      return const Center(child: HexagonalLoadingIndicator());
    }
    if (_searchError != null && _results.isEmpty) {
      return Center(child: Text(_searchError!));
    }
    if (_results.isEmpty) {
      return const Center(child: Text('No pools found'));
    }
    final Client client = context.read<Client>();
    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 220,
        childAspectRatio: 0.72,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: _results.length + 1,
      itemBuilder: (context, index) {
        if (index == _results.length) {
          return Center(
            child: TextButton(
              onPressed: _searchLoading || _searchExhausted
                  ? null
                  : () => _search(),
              child: Text(_searchExhausted ? 'No more pools' : 'Load more'),
            ),
          );
        }
        final Post post = _results[index];
        final int rootId = post.relationships.parentId ?? post.id;
        final String title = post.description.split('\n').first.trim().isEmpty
            ? 'Pixiv artwork'
            : post.description.split('\n').first.trim();
        final int pageCount = post.relationships.children.length + 1;
        return Card(
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => openPixivMultiPagePool(
              context,
              client,
              rootId: rootId,
              title: title,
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
                            headers: mediaHttpHeaders(post.preview!),
                            errorBuilder: (_, _, _) =>
                                const Center(child: Icon(Icons.broken_image)),
                          ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
                      if (post.uploaderName != null)
                        InkWell(
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => preserveClientRoute(
                                context,
                                PixivCollectionsPage(
                                  initialQuery: 'user:${post.uploaderId}',
                                ),
                              ),
                            ),
                          ),
                          child: Text(
                            post.uploaderName!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                        ),
                      Text('$pageCount pages'),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// An expandable grid of posts, shared by the Pixiv
/// collection pool and the multi-image work pool (Okami
/// 2026-12-11): the first works show with a "View more" /
/// "Show all" button that only unfolds the grid and shows the
/// rest — it never switches the viewer (the sliding reader
/// belongs to the manga pool). Tapping a tile opens the post
/// detail gallery over the full list.
class _ExpandablePostGrid extends StatefulWidget {
  const _ExpandablePostGrid({required this.posts, required this.moreLabel});

  final List<Post> posts;
  final String moreLabel;

  @override
  State<_ExpandablePostGrid> createState() => _ExpandablePostGridState();
}

class _ExpandablePostGridState extends State<_ExpandablePostGrid> {
  bool _expanded = false;

  /// Works shown before "View more"/"Show all" expands the grid.
  static const int _initialWorks = 12;

  @override
  Widget build(BuildContext context) {
    final List<Post> posts = widget.posts;
    final List<Post> visible = _expanded || posts.length <= _initialWorks
        ? posts
        : posts.sublist(0, _initialWorks);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 220,
            childAspectRatio: 0.8,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
          ),
          itemCount: visible.length,
          itemBuilder: (context, i) {
            final Post post = visible[i];
            // Visible posts are the first ones in order, so the
            // index doubles as the index into the full list.
            return post.preview == null
                ? Card(child: Icon(mediaKindIcon(postMediaKind(post))))
                : InkWell(
                    onTap: () => pushPostListDetailGallery(
                      context,
                      posts: posts,
                      initialIndex: i,
                    ),
                    child: MediaKindOverlay(
                      kind: postMediaKind(post),
                      child: Image.network(
                        post.preview!,
                        fit: BoxFit.cover,
                        headers: mediaHttpHeaders(post.preview!),
                        errorBuilder: (_, _, _) =>
                            Icon(mediaKindIcon(postMediaKind(post))),
                      ),
                    ),
                  );
          },
        ),
        if (!_expanded && posts.length > _initialWorks)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: FilledButton(
              onPressed: () => setState(() => _expanded = true),
              child: Text(
                '${widget.moreLabel} '
                '(${posts.length - _initialWorks} more)',
              ),
            ),
          ),
      ],
    );
  }
}

/// Loader for a Pixiv manga pool: one detail + `/pages`
/// fetch serves every page, chained in reading order so the
/// shared [SyntheticChainPoolPage] walk follows them. The
/// chained relationships live only in the pool's own posts —
/// nothing is written to the post cache, so the detail and
/// Children views keep their real relationships.
SyntheticChainLoader pixivMangaPoolLoader(Dio dio, int rootId) {
  Map<String, dynamic>? detailJson;
  List<Object?>? pageList;
  Future<(Map<String, dynamic>, List<Object?>)> load(
    CancelToken cancelToken,
  ) async {
    final Map<String, dynamic>? cachedDetail = detailJson;
    final List<Object?>? cachedPages = pageList;
    if (cachedDetail != null && cachedPages != null) {
      return (cachedDetail, cachedPages);
    }
    final ({Map<String, dynamic> detail, List<Object?> pages, int illustType})
    loaded = await pixivIllustDetailAndPages(
      dio,
      rootId,
      cancelToken: cancelToken,
    );
    detailJson = loaded.detail;
    pageList = loaded.pages;
    return (loaded.detail, loaded.pages);
  }

  return (int id, CancelToken cancelToken) async {
    final (Map<String, dynamic> json, List<Object?> pages) = await load(
      cancelToken,
    );
    final int count = pages.isEmpty ? 1 : pages.length;
    final ({int illustId, int page})? decoded = pixivDecodePagePostId(id);
    final int pageIndex = id == rootId ? 0 : (decoded?.page ?? -1);
    if (pageIndex < 0 || pageIndex >= count) {
      throw const PixivException(
        'Could not load that Pixiv manga page: the work is '
        'unavailable (deleted, private, or R18 without sign-in).',
      );
    }
    final Post? post = pixivPostFromDetail(json, page: pageIndex, pages: pages);
    if (post == null) {
      throw const PixivException(
        'That Pixiv artwork is unavailable (deleted, private, or '
        'R18 without sign-in).',
      );
    }
    final int? next = pageIndex + 1 < pages.length
        ? pixivPagePostId(rootId, pageIndex + 1)
        : null;
    return post.copyWith(
      relationships: Relationships(
        parentId: pageIndex > 0 ? rootId : null,
        hasChildren: next != null,
        hasActiveChildren: next != null ? true : null,
        children: next == null ? const [] : [next],
      ),
    );
  };
}

/// Opens a Pixiv multi-page work as its pool, shared by the
/// post detail Pools section and the Pools page search (Okami
/// 2026-12-11): a manga opens as the sliding reader, a
/// multi-image illustration as its pool. Both carry the
/// three reading modes in the book-button menu (§102). The
/// work stays a normal post everywhere else.
void openPixivMultiPagePool(
  BuildContext context,
  Client client, {
  required int rootId,
  required String title,
}) {
  final bool isManga = pixivIllustTypeOf(rootId) == 1;
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (context) => Provider<Client>.value(
        value: client,
        child: isManga
            ? SyntheticChainPoolPage(
                title: title,
                rootId: rootId,
                poolKey: 'parent:$rootId',
                shareUrl: pixivArtworkUrl(rootId),
                loader: pixivMangaPoolLoader(client.dio, rootId),
              )
            : PixivMultiPageGridPoolPage(
                title: title,
                rootId: rootId,
                poolKey: 'parent:$rootId',
                shareUrl: pixivArtworkUrl(rootId),
              ),
      ),
    ),
  );
}

/// A multi-image Pixiv illustration as a pool (Okami
/// 2026-12-11, e.g. #153082651, 1/4 with "Show all" on the
/// site): grid unfolds with "Show all", and Read down /
/// Sideways read the pages in order (§102). The work stays
/// a normal post
/// everywhere else. Like state lives on the work itself: the
/// pages open their post detail with the existing post like,
/// and the pool About keeps Subscribe, NSFW/AI marks and Send
/// to Comics; no new like button.
class PixivMultiPageGridPoolPage extends StatefulWidget {
  const PixivMultiPageGridPoolPage({
    super.key,
    required this.title,
    required this.rootId,
    required this.poolKey,
    this.shareUrl,
  });

  final String title;
  final int rootId;
  final String poolKey;
  final String? shareUrl;

  @override
  State<PixivMultiPageGridPoolPage> createState() =>
      _PixivMultiPageGridPoolPageState();
}

class _PixivMultiPageGridPoolPageState
    extends State<PixivMultiPageGridPoolPage> {
  List<Post> _pages = const [];
  bool _loading = true;
  Object? _error;
  bool _started = false;
  ComicViewMode _mode = ComicViewMode.grid;

  void _setMode(ComicViewMode mode) {
    setState(() => _mode = mode);
    saveComicViewMode(mode);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    loadComicViewMode().then((mode) {
      if (mounted) setState(() => _mode = mode);
    });
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final ({Map<String, dynamic> detail, List<Object?> pages, int illustType})
      loaded = await pixivIllustDetailAndPages(
        context.read<Client>().dio,
        widget.rootId,
      );
      final int count = loaded.pages.isEmpty ? 1 : loaded.pages.length;
      final List<Post> posts = [
        for (int i = 0; i < count; i++)
          if (pixivPostFromDetail(loaded.detail, page: i, pages: loaded.pages)
              case final Post post)
            post,
      ];
      if (!mounted) return;
      setState(() {
        _pages = posts;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<Post> pages = _pages;
    final Post? first = pages.firstOrNull;
    return Scaffold(
      appBar: DefaultAppBar(
        title: Text(widget.title),
        actions: [
          // §102: book-button reading modes, same menu and
          // preference as Comics and the other Gallery pools.
          ComicViewModeMenuButton(mode: _mode, onChanged: _setMode),
          IconButton(
            icon: const Icon(Icons.info_outline),
            tooltip: 'About',
            onPressed: () => showSyntheticPoolAbout(
              context: context,
              title: widget.title,
              shareUrl: widget.shareUrl,
              poolKey: widget.poolKey,
              artist: first?.uploaderName,
              cover: first?.preview,
              count: pages.isEmpty ? null : pages.length,
              pages: pages.isEmpty ? null : pages,
            ),
          ),
          const ContextDrawerButton(),
        ],
      ),
      drawer: const RouterDrawer(),
      endDrawer: ContextDrawer(
        title: const Text('Pool'),
        children: [
          if (first != null && first.uploaderId > 0)
            ListTile(
              leading: const Icon(Icons.person),
              title: Text(first.uploaderName ?? 'Artist'),
              subtitle: const Text('Artist uploads'),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => preserveClientRoute(
                    context,
                    PostsPage(
                      params: PostParams(tags: 'user:${first.uploaderId}'),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      body: LimitedWidthLayout(
        child: _loading && pages.isEmpty
            ? const Center(child: HexagonalLoadingIndicator())
            : _error != null && pages.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Failed to load these pages: $_error',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _load,
                        child: const Text('Try again'),
                      ),
                    ],
                  ),
                ),
              )
            : SingleChildScrollView(
                child: _mode == ComicViewMode.grid
                    ? _ExpandablePostGrid(posts: pages, moreLabel: 'Show all')
                    : PoolPostsView(
                        posts: pages,
                        mode: _mode,
                        shrinkWrap: true,
                        onTapPost: (i) => pushPostListDetailGallery(
                          context,
                          posts: pages,
                          initialIndex: i,
                        ),
                      ),
              ),
      ),
    );
  }
}

/// One Pixiv collection as a synthetic pool (Okami
/// 2026-12-11, screenshots of collection 35918699754047298454):
/// an expandable grid, like the site — the initial grid shows
/// the first works with a "View more" button that only expands
/// the grid and shows more images (it never switches the
/// viewer; the sliding reader is the manga pool's mechanism,
/// not the collection's). Below the grid: title, description,
/// tags (existing TagCard chips) and the served like/view
/// counts with the published date. No new buttons: the
/// collection's own like/bookmark action has no verified
/// route, so the counts are display only, and the works keep
/// the existing post like in their detail. About with local
/// Subscribe + NSFW/AI marks + Send to Comics (shared
/// synthetic-pool About), artist selectable to their uploads.
class PixivCollectionPoolPage extends StatefulWidget {
  const PixivCollectionPoolPage({
    super.key,
    required this.collectionId,
    this.title,
    this.cover,
  });

  final String collectionId;
  final String? title;
  final String? cover;

  @override
  State<PixivCollectionPoolPage> createState() =>
      _PixivCollectionPoolPageState();
}

class _PixivCollectionPoolPageState extends State<PixivCollectionPoolPage> {
  PixivCollection? _collection;
  bool _loading = true;
  Object? _error;
  bool _started = false;
  ComicViewMode _mode = ComicViewMode.grid;

  void _setMode(ComicViewMode mode) {
    setState(() => _mode = mode);
    saveComicViewMode(mode);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    loadComicViewMode().then((mode) {
      if (mounted) setState(() => _mode = mode);
    });
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final PixivCollection collection = await fetchPixivCollection(
        context.read<Client>().dio,
        widget.collectionId,
      );
      if (!mounted) return;
      setState(() {
        _collection = collection;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final PixivCollection? collection = _collection;
    final String title =
        collection?.title ?? widget.title ?? 'Pixiv collection';
    final List<Post> posts = collection?.posts ?? const [];
    return Scaffold(
      appBar: DefaultAppBar(
        title: Text(title),
        actions: [
          // §102: book-button reading modes, same menu and
          // preference as Comics and the other Gallery pools.
          ComicViewModeMenuButton(mode: _mode, onChanged: _setMode),
          IconButton(
            icon: const Icon(Icons.info_outline),
            tooltip: 'About',
            onPressed: () => showSyntheticPoolAbout(
              context: context,
              title: title,
              description: collection?.description ?? '',
              shareUrl: pixivCollectionUrl(widget.collectionId),
              poolKey: 'pixiv-collection:${widget.collectionId}',
              artist: collection?.artistName,
              cover: collection?.cover ?? widget.cover,
              count: posts.isEmpty ? null : posts.length,
              pages: posts.isEmpty ? null : posts,
            ),
          ),
          const ContextDrawerButton(),
        ],
      ),
      drawer: const RouterDrawer(),
      endDrawer: ContextDrawer(
        title: const Text('Pool'),
        children: [
          if (collection?.artistId != null)
            ListTile(
              leading: const Icon(Icons.person),
              title: Text(collection!.artistName ?? 'Artist'),
              subtitle: const Text('Artist uploads'),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => preserveClientRoute(
                    context,
                    PostsPage(
                      params: PostParams(tags: 'user:${collection.artistId}'),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      body: LimitedWidthLayout(
        child: _loading && posts.isEmpty
            ? const Center(child: HexagonalLoadingIndicator())
            : _error != null && posts.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Failed to load this collection: $_error',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _load,
                        child: const Text('Try again'),
                      ),
                    ],
                  ),
                ),
              )
            : SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_mode == ComicViewMode.grid)
                      _ExpandablePostGrid(posts: posts, moreLabel: 'View more')
                    else
                      PoolPostsView(
                        posts: posts,
                        mode: _mode,
                        shrinkWrap: true,
                        onTapPost: (i) => pushPostListDetailGallery(
                          context,
                          posts: posts,
                          initialIndex: i,
                        ),
                      ),
                    const Divider(),
                    _collectionInfo(collection, title),
                  ],
                ),
              ),
      ),
    );
  }

  /// Title, description, tags and served counts below the grid,
  /// as the site shows them. Tags are the existing TagCard
  /// chips ("#tag translation"); likes/views are display only —
  /// the collection's own like/bookmark action has no verified
  /// route, so no like button is added.
  Widget _collectionInfo(PixivCollection? collection, String title) {
    final String? description = collection?.description;
    final List<({String tag, String? translation})> tags =
        collection?.tags ?? const [];
    final int? likes = collection?.likeCount;
    final int? views = collection?.viewCount;
    final String? published = collection?.publishedAt;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          if (description != null && description.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(description),
          ],
          if (tags.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final tag in tags)
                  TagCard(
                    tag: tag.tag,
                    category: 'general',
                    label: tag.translation == null
                        ? null
                        : '${tag.tag} ${tag.translation}',
                  ),
              ],
            ),
          ],
          if (likes != null || views != null || published != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                if (likes != null) ...[
                  const Icon(Icons.favorite, size: 18),
                  const SizedBox(width: 4),
                  Text('$likes'),
                  const SizedBox(width: 16),
                ],
                if (views != null) ...[
                  const Icon(Icons.visibility, size: 18),
                  const SizedBox(width: 4),
                  Text('$views'),
                  const SizedBox(width: 16),
                ],
                if (published != null) Text(published),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
