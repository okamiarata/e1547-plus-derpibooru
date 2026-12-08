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
  final int pages =
      int.tryParse(
        RegExp(r'(\d+)\s+pages').firstMatch(post.description)?.group(1) ?? '',
      ) ??
      post.relationships.children.length;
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
      final List<Post> posts = await context.read<Client>().posts.page(
        page: _page,
        query: {'tags': _controller.text.trim()},
      );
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
                              builder: (context) =>
                                  TailspacePoolReaderPage(pool: pool),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: post.preview == null
                                    ? const Center(
                                        child: Icon(Icons.auto_stories),
                                      )
                                    : Image.network(
                                        post.preview!,
                                        fit: BoxFit.cover,
                                        width: double.infinity,
                                        errorBuilder: (_, _, _) => const Center(
                                          child: Icon(Icons.broken_image),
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
                                    Text('${pool.postCount} pages'),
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
  const TailspacePoolReaderPage({super.key, required this.pool});

  final Pool pool;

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
                actions: const [ContextDrawerButton()],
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
