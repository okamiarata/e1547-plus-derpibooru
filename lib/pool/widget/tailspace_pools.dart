import 'package:e1547/client/client.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/widget/references.dart';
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
  return Pool(
    id: post.id,
    name: title.isEmpty ? 'Tailspace comic ${post.id}' : title,
    createdAt: post.createdAt,
    updatedAt: post.updatedAt ?? post.createdAt,
    description: post.uploaderName ?? '',
    postIds: [post.id],
    postCount: pages,
    active: true,
  );
}

/// Tailspace Pools: each comic is a pool. Search by tags and
/// artist selection reuse the existing Tailspace browse/artist
/// translation; results are comics (pools), never pages.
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
  bool _loading = true;
  String? _error;
  int _page = 1;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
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
                : _posts.isEmpty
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
                    itemCount: _posts.length + 1,
                    itemBuilder: (context, index) {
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

/// Synthetic pool reader for parent/children chains without a
/// server pool object (FurAffinity prev/next): follows the
/// children chain sequentially, grid/reader toggle, About with
/// local Subscribe + NSFW/AI marks. Parent/Children stay on
/// the post detail; this is the Pool view.
class SyntheticChainPoolPage extends StatefulWidget {
  const SyntheticChainPoolPage({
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
  State<SyntheticChainPoolPage> createState() => _SyntheticChainPoolPageState();
}

class _SyntheticChainPoolPageState extends State<SyntheticChainPoolPage> {
  late Future<List<Post>> _future = _load();
  bool _reader = true;
  Future<List<Post>> _load() async {
    final Client client = context.read<Client>();
    final List<Post> posts = [];
    final Set<int> seen = {};
    int? next = widget.rootId;
    while (next != null && seen.add(next) && posts.length < 200) {
      final Post post = await client.posts.get(id: next);
      posts.add(post);
      next = post.relationships.children.firstOrNull;
    }
    return posts;
  }

  @override
  Widget build(BuildContext context) {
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
            ),
          ),
          IconButton(
            icon: Icon(_reader ? Icons.grid_view : Icons.auto_stories),
            tooltip: _reader ? 'Grid' : 'Pool reader',
            onPressed: () => setState(() => _reader = !_reader),
          ),
        ],
      ),
      body: FutureBuilder<List<Post>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Could not load this comic from its source. '
                      'Check the connection/session for that source '
                      'and retry.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                  FilledButton.tonal(
                    onPressed: () => setState(() => _future = _load()),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            );
          }
          final List<Post>? posts = snapshot.data;
          if (posts == null) {
            return const Center(child: HexagonalLoadingIndicator());
          }
          if (_reader) {
            // Reader loads sample/full, never the stretched
            // thumbnail (mleonheart parent comic evidence);
            // grid keeps the thumbnail. Tap opens detail/
            // Gallery viewer.
            return ListView.builder(
              itemCount: posts.length,
              itemBuilder: (context, i) {
                final String? url =
                    posts[i].sample ?? posts[i].file ?? posts[i].preview;
                if (url == null) {
                  return ListTile(
                    leading: Icon(mediaKindIcon(postMediaKind(posts[i]))),
                    title: Text(posts[i].description),
                    onTap: () => pushResolvedPostDetail(context, posts[i]),
                  );
                }
                return InkWell(
                  onTap: () => pushResolvedPostDetail(context, posts[i]),
                  child: MediaKindOverlay(
                    kind: postMediaKind(posts[i]),
                    prominentVideo: true,
                    child: Image.network(url, fit: BoxFit.contain),
                  ),
                );
              },
            );
          }
          return GridView.builder(
            padding: const EdgeInsets.all(12),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 220,
              childAspectRatio: 0.8,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
            ),
            itemCount: posts.length,
            itemBuilder: (context, i) => posts[i].preview == null
                ? Card(child: Icon(mediaKindIcon(postMediaKind(posts[i]))))
                : InkWell(
                    onTap: () => pushResolvedPostDetail(context, posts[i]),
                    child: MediaKindOverlay(
                      kind: postMediaKind(posts[i]),
                      child: Image.network(
                        posts[i].preview!,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
          );
        },
      ),
    );
  }
}
