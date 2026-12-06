import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// The Pools page for a Twitter / X identity: Twitter has no
/// comics or pools, so this page lists Twitter lists instead (see
/// TWITTER.md).
///
/// The search is by list name (`GET {instance}/search?f=lists&q=...`):
/// there is no "everything" list and no per-user lists page
/// (`/{handle}/lists` answers Nitter's "Unsupported feature" page).
/// Tapping a list opens its timeline ([TwitterListPage]).
class TwitterListsPage extends StatefulWidget {
  const TwitterListsPage({super.key});

  @override
  State<TwitterListsPage> createState() => _TwitterListsPageState();
}

class _TwitterListsPageState extends State<TwitterListsPage> {
  final TextEditingController _searchController = TextEditingController();
  List<TwitterList> _lists = const [];
  String? _cursor;
  String? _query;
  bool _loading = false;
  bool _loadingMore = false;
  Object? _error;
  Object? _loadMoreError;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final String query = _searchController.text.trim();
    if (query.isEmpty || _loading) return;
    setState(() {
      _loading = true;
      _error = null;
      _loadMoreError = null;
      _query = query;
    });
    try {
      final (:lists, :nextCursor) = await context
          .read<Client>()
          .pools
          .searchTwitterLists(query: query);
      if (!mounted) return;
      setState(() {
        _lists = lists;
        _cursor = nextCursor;
        _loading = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    final String? query = _query;
    final String? cursor = _cursor;
    if (query == null || cursor == null || _loadingMore) return;
    setState(() {
      _loadingMore = true;
      _loadMoreError = null;
    });
    try {
      final (:lists, :nextCursor) = await context
          .read<Client>()
          .pools
          .searchTwitterLists(query: query, cursor: cursor);
      if (!mounted) return;
      setState(() {
        final Set<int> seen = _lists.map((list) => list.id).toSet();
        _lists = [..._lists, ...lists.where((list) => seen.add(list.id))];
        _cursor = nextCursor;
        _loadingMore = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _loadMoreError = e;
        _loadingMore = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final Object? error = _error;
    return Column(
      children: [
        Padding(
          padding: defaultListPadding.copyWith(bottom: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              TextField(
                controller: _searchController,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  hintText: 'Search lists, e.g. furry artists',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.arrow_forward),
                    tooltip: 'Search',
                    onPressed: _search,
                  ),
                ),
              ),
              Text(
                'Twitter has no comics, so this page shows Twitter '
                'lists instead: search for a list by name and open '
                'it to read its timeline.',
                style: TextStyle(fontSize: 12, color: dimTextColor(context)),
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : error != null && _lists.isEmpty
              ? IconMessage(
                  title: Text(
                    'Failed to load lists: $error',
                    textAlign: TextAlign.center,
                  ),
                  icon: const Icon(Icons.error_outline),
                  action: FilledButton(
                    onPressed: _search,
                    child: const Text('Try again'),
                  ),
                )
              : _lists.isEmpty
              ? IconMessage(
                  title: Text(
                    _query == null
                        ? 'Search for a Twitter list by name'
                        : 'No lists found for "$_query"',
                    textAlign: TextAlign.center,
                  ),
                  icon: const Icon(Icons.list),
                )
              : RefreshIndicator(
                  onRefresh: () async => _search(),
                  child: ListView.builder(
                    padding: defaultActionListPadding,
                    itemCount:
                        _lists.length +
                        ((_cursor != null || _loadMoreError != null) ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index >= _lists.length) {
                        final Object? loadMoreError = _loadMoreError;
                        if (loadMoreError != null) {
                          return ListTile(
                            leading: const Icon(Icons.error_outline),
                            title: Text('Failed to load more: $loadMoreError'),
                            trailing: FilledButton(
                              onPressed: _loadMore,
                              child: const Text('Retry'),
                            ),
                          );
                        }
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Center(
                            child: _loadingMore
                                ? const CircularProgressIndicator()
                                : FilledButton(
                                    onPressed: _loadMore,
                                    child: const Text('Load more'),
                                  ),
                          ),
                        );
                      }
                      final TwitterList list = _lists[index];
                      return TwitterListTile(
                        list: list,
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) => TwitterListPage(list: list),
                          ),
                        ),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }
}

/// One Twitter list row: its banner, name, owner and member count,
/// and its description when it has one.
class TwitterListTile extends StatelessWidget {
  const TwitterListTile({super.key, required this.list, this.onPressed});

  final TwitterList list;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final String? bannerUrl = list.bannerUrl;
    final String owner = list.ownerHandle == null
        ? 'Unknown owner'
        : list.ownerName == null
        ? '@${list.ownerHandle}'
        : '${list.ownerName} (@${list.ownerHandle})';
    final String members = list.memberCount == null
        ? ''
        : ' · ${list.memberCount} members';
    return ListTile(
      leading: bannerUrl == null
          ? const Icon(Icons.list)
          : ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: SizedBox(
                width: 56,
                height: 56,
                child: CachedNetworkImage(
                  imageUrl: bannerUrl,
                  fit: BoxFit.cover,
                  errorWidget: defaultErrorBuilder,
                  cacheManager: context.read<BaseCacheManager>(),
                ),
              ),
            ),
      title: Text(list.name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$owner$members',
            style: TextStyle(fontSize: 12, color: dimTextColor(context)),
          ),
          if (list.description != null)
            Text(
              list.description!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ),
      onTap: onPressed,
    );
  }
}

/// The timeline of a Twitter list, opened from [TwitterListsPage]:
/// the list's tweets in chronological order (newest first, the
/// order Nitter serves them), with photos and videos like the
/// search results. Pages load with the instance's `cursor` (the
/// "Load more" link).
class TwitterListPage extends StatefulWidget {
  const TwitterListPage({super.key, required this.list});

  final TwitterList list;

  @override
  State<TwitterListPage> createState() => _TwitterListPageState();
}

class _TwitterListPageState extends State<TwitterListPage> {
  Client? _client;
  List<Post> _posts = const [];
  String? _cursor;
  bool _loading = true;
  bool _loadingMore = false;
  Object? _error;
  Object? _loadMoreError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final Client client = context.read<Client>();
    if (_client != client) {
      _client = client;
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _loadMoreError = null;
    });
    try {
      final (:posts, :nextCursor) = await context
          .read<Client>()
          .pools
          .twitterListTimeline(id: widget.list.id);
      if (!mounted) return;
      setState(() {
        _posts = posts;
        _cursor = nextCursor;
        _loading = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    final String? cursor = _cursor;
    if (cursor == null || _loadingMore) return;
    setState(() {
      _loadingMore = true;
      _loadMoreError = null;
    });
    try {
      final (:posts, :nextCursor) = await context
          .read<Client>()
          .pools
          .twitterListTimeline(id: widget.list.id, cursor: cursor);
      if (!mounted) return;
      setState(() {
        final Set<int> seen = _posts.map((post) => post.id).toSet();
        _posts = [..._posts, ...posts.where((post) => seen.add(post.id))];
        _cursor = nextCursor;
        _loadingMore = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _loadMoreError = e;
        _loadingMore = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final Client client = context.watch<Client>();
    final TwitterList list = widget.list;
    return FilterControllerProvider<PostFilter, Post>(
      create: (_) => PostFilter(client),
      keys: (_) => [client],
      child: AdaptiveScaffold(
        appBar: DefaultAppBar(
          title: Text(list.name),
          actions: const [ContextDrawerButton()],
        ),
        drawer: const RouterDrawer(),
        body: LimitedWidthLayout(
          child: TileLayout(
            child: Builder(
              builder: (context) {
                final Object? error = _error;
                if (_loading) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (error != null && _posts.isEmpty) {
                  return IconMessage(
                    title: Text(
                      'Failed to load this list: $error',
                      textAlign: TextAlign.center,
                    ),
                    icon: const Icon(Icons.error_outline),
                    action: FilledButton(
                      onPressed: _load,
                      child: const Text('Try again'),
                    ),
                  );
                }
                final FilterController<Post>? filter = context
                    .watch<FilterController<Post>?>();
                final List<Post> posts = _posts
                    .where((post) => filter?.filter(post) ?? true)
                    .toList();
                if (posts.isEmpty) {
                  return const IconMessage(
                    title: Text('No posts in this list'),
                    icon: Icon(Icons.list),
                  );
                }
                final TileLayoutData layout = TileLayout.of(context);
                final String owner = list.ownerHandle == null
                    ? 'Unknown owner'
                    : list.ownerName == null
                    ? '@${list.ownerHandle}'
                    : '${list.ownerName} (@${list.ownerHandle})';
                final String members = list.memberCount == null
                    ? ''
                    : ' · ${list.memberCount} members';
                return CustomScrollView(
                  primary: true,
                  slivers: [
                    SliverPadding(
                      padding: defaultListPadding.copyWith(bottom: 4),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 4,
                          children: [
                            Text(
                              '$owner$members',
                              style: TextStyle(
                                fontSize: 12,
                                color: dimTextColor(context),
                              ),
                            ),
                            if (list.description != null)
                              Text(list.description!),
                          ],
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: defaultListPadding.copyWith(top: 0),
                      sliver: SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: layout.crossAxisCount,
                          childAspectRatio: 1 / layout.tileHeightFactor,
                        ),
                        itemCount: posts.length,
                        itemBuilder: (context, index) => ImageCacheSizeProvider(
                          size: TileLayout.of(context).tileSize * 2,
                          child: PostTile(post: posts[index]),
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Center(
                          child: _loadMoreError != null
                              ? Column(
                                  spacing: 8,
                                  children: [
                                    Text(
                                      'Failed to load more: $_loadMoreError',
                                    ),
                                    FilledButton(
                                      onPressed: _loadMore,
                                      child: const Text('Retry'),
                                    ),
                                  ],
                                )
                              : _cursor != null
                              ? _loadingMore
                                    ? const CircularProgressIndicator()
                                    : FilledButton(
                                        onPressed: _loadMore,
                                        child: const Text('Load more'),
                                      )
                              : const Text('No more posts'),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
