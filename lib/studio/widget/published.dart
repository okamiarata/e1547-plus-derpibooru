import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// Which mark a filter chip shows on the published-works pages.
enum _MarkFilter {
  all('All'),
  commission('Commissions'),
  artwork('Artworks'),
  unmarked('Unmarked');

  const _MarkFilter(this.label);

  final String label;
}

/// The Commissions page (`kind: commission`) and the Artworks page
/// (`kind: artwork`): the user's own published posts on the active
/// source, each with a local mark.
///
/// The list is the active source's uploader search
/// (`uploader:<username>`, translated per host by the existing
/// adapters — Philomena, e621 family, FurAffinity), so it needs a
/// signed-in account. The mark lives only in the local database
/// (`studio_published_table`): tap the badge on a tile to cycle
/// unmarked → commission → artwork → unmarked. The chips filter
/// the loaded posts by mark (the filter is client-side, over the
/// pages already loaded).
class PublishedWorksPage extends StatefulWidget {
  const PublishedWorksPage({super.key, required this.kind});

  final PublishedWorkKind kind;

  @override
  State<PublishedWorksPage> createState() => _PublishedWorksPageState();
}

class _PublishedWorksPageState extends State<PublishedWorksPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late _MarkFilter _filter = switch (widget.kind) {
    PublishedWorkKind.commission => _MarkFilter.commission,
    PublishedWorkKind.artwork => _MarkFilter.artwork,
  };

  late Future<Map<int, PublishedWorkKind>> _marksFuture = _loadMarks();

  Future<Map<int, PublishedWorkKind>> _loadMarks() {
    final String host = Uri.parse(context.read<Client>().host).host;
    return _repository.allMarks(host);
  }

  @override
  void initState() {
    super.initState();
    StudioRepository.version.addListener(_refreshMarks);
  }

  @override
  void dispose() {
    StudioRepository.version.removeListener(_refreshMarks);
    super.dispose();
  }

  void _refreshMarks() {
    if (!mounted) return;
    setState(() => _marksFuture = _loadMarks());
  }

  bool _matchesFilter(Post post, Map<int, PublishedWorkKind> marks) {
    final PublishedWorkKind? mark = marks[post.id];
    return switch (_filter) {
      _MarkFilter.all => true,
      _MarkFilter.commission => mark == PublishedWorkKind.commission,
      _MarkFilter.artwork => mark == PublishedWorkKind.artwork,
      _MarkFilter.unmarked => mark == null,
    };
  }

  Future<void> _cycleMark(
    String host,
    Post post,
    Map<int, PublishedWorkKind> marks,
  ) async {
    final PublishedWorkKind? current = marks[post.id];
    final PublishedWorkKind? next = switch (current) {
      null => PublishedWorkKind.commission,
      PublishedWorkKind.commission => PublishedWorkKind.artwork,
      PublishedWorkKind.artwork => null,
    };
    if (next == null) {
      await _repository.clearMark(host, post.id);
    } else {
      await _repository.setMark(host, post.id, next);
    }
    _refreshMarks();
  }

  @override
  Widget build(BuildContext context) {
    final Client client = context.watch<Client>();
    final String? username = client.identity.username;
    final String host = Uri.parse(client.host).host;
    final String title = widget.kind == PublishedWorkKind.commission
        ? 'Commissions'
        : 'Artworks';
    if (username == null) {
      return Scaffold(
        appBar: TransparentAppBar(child: DefaultAppBar(title: Text(title))),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.person_off, size: 48),
                SizedBox(height: 16),
                Text(
                  'Sign in to see your published works',
                  style: TextStyle(fontSize: 20),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: 8),
                Text(
                  'This page lists the posts you uploaded on the '
                  'active source — it needs an account with a username.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      );
    }
    return FilterControllerProvider<PostFilter, Post>(
      create: (_) => PostFilter(client),
      keys: (_) => [client],
      child: ChangeNotifierProvider(
        create: (_) => PostParamsController(
          initial: PostParams(tags: 'uploader:$username order:id_desc'),
          canSearch: false,
        ),
        child: ChangeNotifierProvider(
          create: (_) => PostDisplayController(),
          child: AdaptiveScaffold(
            appBar: DefaultAppBar(title: Text(title)),
            drawer: const RouterDrawer(),
            body: LimitedWidthLayout(
              child: ListenableBuilder(
                listenable: context.watch<Settings>().tileSize,
                builder: (context, child) => TileLayout(
                  tileSize: context.watch<Settings>().tileSize.value,
                  child: PostPageQueryBuilder(
                    builder: (context, state, query) =>
                        FutureBuilder<Map<int, PublishedWorkKind>>(
                          future: _marksFuture,
                          builder: (context, marksSnapshot) {
                            final Map<int, PublishedWorkKind> marks =
                                marksSnapshot.data ?? {};
                            final PagingState<int, Post> filtered = PagingState(
                              pages: state.paging.pages
                                  ?.map(
                                    (page) => page
                                        .where(
                                          (post) => _matchesFilter(post, marks),
                                        )
                                        .toList(),
                                  )
                                  .toList(),
                              keys: state.paging.keys,
                              error: state.paging.error,
                              isLoading: state.paging.isLoading,
                              hasNextPage: state.paging.hasNextPage,
                            );
                            return CustomScrollView(
                              primary: true,
                              slivers: [
                                SliverToBoxAdapter(
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      16,
                                      8,
                                      16,
                                      0,
                                    ),
                                    child: SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      child: Row(
                                        children: [
                                          for (final _MarkFilter filter
                                              in _MarkFilter.values) ...[
                                            if (filter !=
                                                _MarkFilter.values.first)
                                              const SizedBox(width: 8),
                                            ChoiceChip(
                                              label: Text(filter.label),
                                              selected: _filter == filter,
                                              onSelected: (_) => setState(
                                                () => _filter = filter,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                SliverPadding(
                                  padding: defaultActionListPadding,
                                  sliver: _PublishedGridSliver(
                                    state: filtered,
                                    fetchNextPage: query.getNextPage,
                                    marks: marks,
                                    onCycleMark: (post) =>
                                        _cycleMark(host, post, marks),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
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

/// The user's posts grid, mirroring `PostGridSliver` but with a
/// mark badge on every tile (tap it to cycle the post's mark).
class _PublishedGridSliver extends StatelessWidget {
  const _PublishedGridSliver({
    required this.state,
    required this.fetchNextPage,
    required this.marks,
    required this.onCycleMark,
  });

  final PagingState<int, Post> state;

  final VoidCallback fetchNextPage;

  final Map<int, PublishedWorkKind> marks;

  final void Function(Post post) onCycleMark;

  @override
  Widget build(BuildContext context) {
    Widget itemBuilder(context, Post post, int index) => ImageCacheSizeProvider(
      size: TileLayout.of(context).tileSize * 2,
      child: Stack(
        fit: StackFit.expand,
        children: [
          PostTile(post: post),
          Positioned(
            top: 4,
            right: 4,
            child: _MarkBadge(
              mark: marks[post.id],
              onTap: () => onCycleMark(post),
            ),
          ),
        ],
      ),
    );

    return SliverSkeletonPaging<Post>(
      state: state,
      fetchNextPage: fetchNextPage,
      ghost: PostGhost.new,
      builder: (context, state, fetchNextPage) => PagedSliverGrid<int, Post>(
        showNewPageErrorIndicatorAsGridChild: false,
        showNewPageProgressIndicatorAsGridChild: false,
        showNoMoreItemsIndicatorAsGridChild: false,
        state: state,
        fetchNextPage: fetchNextPage,
        builderDelegate: defaultPagedChildBuilderDelegate<Post>(
          onRetry: fetchNextPage,
          onEmpty: const Text('No posts'),
          onError: const Text('Failed to load posts'),
          onEnd: const Text('No more posts'),
          itemBuilder: itemBuilder,
        ),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: TileLayout.of(context).crossAxisCount,
          childAspectRatio: 1 / TileLayout.of(context).tileHeightFactor,
        ),
      ),
    );
  }
}

/// The badge on a published post's tile: an outlined bookmark when
/// unmarked, a handshake for a commission, a palette for an
/// artwork. Tap it to cycle the mark.
class _MarkBadge extends StatelessWidget {
  const _MarkBadge({required this.mark, required this.onTap});

  final PublishedWorkKind? mark;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (IconData icon, String tooltip) = switch (mark) {
      null => (
        Icons.bookmark_border,
        'Mark as commission (tap again for artwork)',
      ),
      PublishedWorkKind.commission => (
        Icons.handshake,
        'Commission — tap for artwork',
      ),
      PublishedWorkKind.artwork => (Icons.palette, 'Artwork — tap to unmark'),
    };
    return Material(
      color: Theme.of(context).colorScheme.surface.withAlpha(200),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Tooltip(
            message: tooltip,
            child: Icon(
              icon,
              size: 20,
              color: mark == null
                  ? Theme.of(context).colorScheme.onSurfaceVariant
                  : Theme.of(context).colorScheme.primary,
            ),
          ),
        ),
      ),
    );
  }
}
