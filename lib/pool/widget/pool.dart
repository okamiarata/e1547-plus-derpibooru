import 'package:e1547/client/client.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';

class PoolPage extends StatelessWidget {
  const PoolPage({super.key, required this.pool, this.orderByOldest});

  final Pool pool;
  final bool? orderByOldest;

  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    final oldestFirst = orderByOldest ?? true;
    return FilterControllerProvider(
      create: (_) => PostFilter(client),
      keys: (_) => [client],
      child: ChangeNotifierProvider(
        create: (_) => PostParamsController(
          initial: PostParams(
            tags: oldestFirst
                ? 'pool:${pool.id} order:pool'
                : 'pool:${pool.id} order:${PostOrder.newest.value}',
          ),
          canSearch: false,
        ),
        child: ChangeNotifierProvider(
          create: (_) => PostDisplayController(PostDisplayType.comic, true),
          child: PoolHistoryConnector(
            pool: pool,
            child: FollowSeenConnector(
              child: PostPageQueryBuilder(
                builder: (context, state, query) => SelectionLayout<Post>(
                  items: state.data?.pages.expand((p) => p).toList(),
                  keyOf: (post) => post.id,
                  child: AdaptiveScaffold(
                    appBar: PostSelectionAppBar(
                      child: DefaultAppBar(
                        title: Text(tagToName(pool.name)),
                        actions: [
                          IconButton(
                            icon: const Icon(Icons.info_outline),
                            tooltip: 'Info',
                            onPressed: () =>
                                showPoolPrompt(context: context, pool: pool),
                          ),
                          const ContextDrawerButton(),
                        ],
                      ),
                    ),
                    endDrawer: ContextDrawer(
                      title: const Text('Pool'),
                      children: [
                        const PoolReaderSwitch(),
                        const PoolOrderSwitch(),
                        const DrawerDenySwitch(),
                        DrawerTagCounter(
                          posts: state.data?.pages.expand((p) => p).toList(),
                          error: state.error,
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
          ),
        ),
      ),
    );
  }
}

/// Derpibooru (Philomena) pools are `comic:`/`series:` tags, so there
/// is no pool object to open — but they still get the pool reader
/// page: the same reader/grid switch, pool order and tag counter as
/// e621 pools, with the pool's display name as the title instead of
/// the raw search query.
class PhilomenaPoolPage extends StatelessWidget {
  const PhilomenaPoolPage({super.key, required this.tag, required this.title});

  /// Full tag, e.g. `series:nnaly's_daily_luna`.
  final String tag;

  /// Display name, e.g. `series:nnaly's daily luna`.
  final String title;

  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    return FilterControllerProvider(
      create: (_) => PostFilter(client),
      keys: (_) => [client],
      child: ChangeNotifierProvider(
        create: (_) => PostParamsController(
          initial: PostParams(tags: '$tag order:id'),
          canSearch: false,
        ),
        child: ChangeNotifierProvider(
          create: (_) => PostDisplayController(PostDisplayType.comic, true),
          child: PostPageQueryBuilder(
            builder: (context, state, query) => SelectionLayout<Post>(
              items: state.data?.pages.expand((p) => p).toList(),
              keyOf: (post) => post.id,
              child: AdaptiveScaffold(
                appBar: PostSelectionAppBar(
                  child: DefaultAppBar(
                    title: Text(tagToName(title)),
                    actions: [
                      IconButton(
                        icon: const Icon(Icons.info_outline),
                        tooltip: 'About',
                        onPressed: () => showSyntheticPoolAbout(
                          context: context,
                          title: tagToName(title),
                          description: tag,
                          followTag: tag,
                          poolKey: tag,
                          pages: state.data?.pages.expand((p) => p).toList(),
                        ),
                      ),
                      const ContextDrawerButton(),
                    ],
                  ),
                ),
                endDrawer: ContextDrawer(
                  title: const Text('Pool'),
                  children: [
                    const PoolReaderSwitch(),
                    const PhilomenaPoolOrderSwitch(),
                    const DrawerDenySwitch(),
                    DrawerTagCounter(
                      posts: state.data?.pages.expand((p) => p).toList(),
                      error: state.error,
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
      ),
    );
  }
}

/// Pool order for Philomena pools: `order:id` reads oldest first
/// (ids increase with creation time), `order:id_desc` newest first.
/// e621's `order:pool` / `order:newest` tokens do not exist on
/// Philomena (see [philomenaSortOrders]).
class PhilomenaPoolOrderSwitch extends StatelessWidget {
  const PhilomenaPoolOrderSwitch({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PostParamsController>();
    final oldestFirst = TagMap(controller.value.tags)['order'] == 'id';
    return SwitchListTile(
      secondary: const Icon(Icons.sort),
      title: const Text('Pool order'),
      subtitle: Text(oldestFirst ? 'oldest first' : 'newest first'),
      value: oldestFirst,
      onChanged: (value) {
        final next = TagMap(controller.value.tags);
        next['order'] = value ? 'id' : 'id_desc';
        controller.update((p) => p.copyWith(tags: next.toString()));
      },
    );
  }
}

class PoolOrderSwitch extends StatelessWidget {
  const PoolOrderSwitch({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PostParamsController>();
    final oldestFirst = controller.value.poolOldestFirst;
    return SwitchListTile(
      secondary: const Icon(Icons.sort),
      title: const Text('Pool order'),
      subtitle: Text(oldestFirst ? 'oldest first' : 'newest first'),
      value: oldestFirst,
      onChanged: (value) {
        final next = TagMap(controller.value.tags);
        if (value) {
          next['order'] = 'pool';
        } else {
          next['order'] = PostOrder.newest.value;
        }
        controller.update((p) => p.copyWith(tags: next.toString()));
      },
    );
  }
}

/// The shared three-mode selector (grid / read down /
/// sideways) for Gallery pools, remembering the same local
/// preference as Creator/Fiction Comics.
class PoolReaderSwitch extends StatelessWidget {
  const PoolReaderSwitch({super.key});

  @override
  Widget build(BuildContext context) {
    final display = context.watch<PostDisplayController>();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.auto_stories),
            title: Text('Pool reader mode'),
          ),
          ComicViewModeSelector(
            mode: display.value.comicViewMode,
            onChanged: (mode) {
              display.value = mode.postDisplayType;
              saveComicViewMode(mode);
              Scaffold.of(context).closeEndDrawer();
            },
          ),
        ],
      ),
    );
  }
}
