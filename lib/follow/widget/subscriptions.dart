import 'package:e1547/client/client.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_sub/flutter_sub.dart';

class FollowsSubscriptionsPage extends StatefulWidget {
  const FollowsSubscriptionsPage({super.key});

  @override
  State<FollowsSubscriptionsPage> createState() =>
      _FollowsSubscriptionsPageState();
}

class _FollowsSubscriptionsPageState extends State<FollowsSubscriptionsPage> {
  SubscriptionClass _cls = SubscriptionClass.tags;

  @override
  Widget build(BuildContext context) {
    return RouterDrawerEntry<FollowsSubscriptionsPage>(
      child: ValueListenableBuilder(
        valueListenable: context.watch<Settings>().filterUnseenFollows,
        builder: (context, filterUnseenFollows, child) =>
            ChangeNotifierProvider<FollowParamsController>(
              create: (_) => FollowParamsController(
                FollowParams(
                  types: const [FollowType.update, FollowType.notify],
                  hasUnseen: filterUnseenFollows ? true : null,
                ),
              ),
              key: ValueKey(filterUnseenFollows),
              child: child,
            ),
        child: SubEffect(
          effect: () {
            final client = context.read<Client>();
            client.followServer.sync();
            return null;
          },
          keys: const [],
          child: FollowPageQueryBuilder(
            builder: (context, state, query) {
              final paramsController = context.read<FollowParamsController>();
              if (paramsController.value.hasUnseen == true &&
                  state is InfiniteQuerySuccess &&
                  (state.data?.pages.expand((p) => p).isEmpty ?? true)) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  paramsController.update((p) => p.copyWith(hasUnseen: null));
                });
              }
              return SelectionLayout<Follow>(
                items: state.data?.pages.expand((p) => p).toList(),
                keyOf: (follow) => follow.id,
                child: PromptActions(
                  child: AdaptiveScaffold(
                    appBar: FollowSelectionAppBar(
                      child: DefaultAppBar(
                        title: Text(context.tr('Subscriptions')),
                        actions: [ContextDrawerButton()],
                      ),
                    ),
                    drawer: routerDrawerFor(context),
                    endDrawer: ContextDrawer(
                      title: Text(context.tr('Subscriptions')),
                      children: [
                        FollowEditingTile(),
                        Divider(),
                        FollowFilterReadTile(),
                        FollowMarkReadTile(),
                        Divider(),
                        FollowForceSyncTile(),
                      ],
                    ),
                    floatingActionButton: AddTagFab(
                      title: switch (_cls) {
                        SubscriptionClass.tags => 'Add tag subscription',
                        SubscriptionClass.pools =>
                          'Add pool subscription (pool id)',
                        SubscriptionClass.artists =>
                          'Add artist subscription (local Subscribe)',
                      },
                      onSubmit: (value) async {
                        value = subscriptionValueForClass(_cls, value);
                        if (value.isEmpty) return;
                        await context.read<Client>().follows.create(
                          tags: value,
                          type: FollowType.update,
                        );
                      },
                    ),
                    body: Column(
                      children: [
                        // §322 Tags / Pools / Artists, one class
                        // at a time at full width, real counts.
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                          child: ValueListenableBuilder<int>(
                            valueListenable: ContentMarks.instance.version,
                            builder: (context, _, _) {
                              final List<Follow> all =
                                  state.data?.pages.expand((p) => p).toList() ??
                                  const [];
                              int count(SubscriptionClass c) =>
                                  all
                                      .where(
                                        (f) => subscriptionClassOf(f.tags) == c,
                                      )
                                      .length +
                                  (c == SubscriptionClass.pools
                                      ? ContentMarks.instance
                                            .poolSubscriptions(
                                              host: context
                                                  .read<Client>()
                                                  .identity
                                                  .host,
                                            )
                                            .length
                                      : 0);
                              return SegmentedButton<SubscriptionClass>(
                                segments: [
                                  ButtonSegment(
                                    value: SubscriptionClass.tags,
                                    icon: const Icon(Icons.sell),
                                    label: Text(
                                      'Tags ${count(SubscriptionClass.tags)}',
                                    ),
                                  ),
                                  ButtonSegment(
                                    value: SubscriptionClass.pools,
                                    icon: const Icon(Icons.auto_stories),
                                    label: Text(
                                      'Pools ${count(SubscriptionClass.pools)}',
                                    ),
                                  ),
                                  ButtonSegment(
                                    value: SubscriptionClass.artists,
                                    icon: const Icon(Icons.person),
                                    label: Text(
                                      'Artists ${count(SubscriptionClass.artists)}',
                                    ),
                                  ),
                                ],
                                selected: {_cls},
                                onSelectionChanged: (selected) =>
                                    setState(() => _cls = selected.first),
                              );
                            },
                          ),
                        ),
                        if (_cls == SubscriptionClass.pools)
                          ValueListenableBuilder<int>(
                            valueListenable: ContentMarks.instance.version,
                            builder: (context, _, _) {
                              final List<PoolSubscriptionRecord> records =
                                  ContentMarks.instance.poolSubscriptions(
                                    host: context.read<Client>().identity.host,
                                  );
                              if (records.isEmpty) {
                                return const SizedBox.shrink();
                              }
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Padding(
                                    padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                                    child: Text(context.tr('Subscribed pools')),
                                  ),
                                  for (final PoolSubscriptionRecord r
                                      in records)
                                    ListTile(
                                      leading: const Icon(Icons.auto_stories),
                                      title: Text(r.title),
                                      subtitle: Text(
                                        [
                                          if (r.artist != null) r.artist!,
                                          if (r.count != null && r.count! > 0)
                                            '${r.count} pages',
                                        ].join(' · '),
                                      ),
                                      trailing: IconButton(
                                        icon: const Icon(Icons.delete),
                                        tooltip: context.tr(
                                          'Remove pool subscription',
                                        ),
                                        onPressed: () => ContentMarks.instance
                                            .removePoolSubscription(
                                              host: r.host,
                                              poolKey: r.poolKey,
                                            ),
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                        Expanded(
                          child: TileLayout(
                            child: Builder(
                              builder: (context) {
                                final List<Follow> items =
                                    (state.data?.pages
                                                .expand((p) => p)
                                                .toList() ??
                                            const <Follow>[])
                                        .where(
                                          (f) =>
                                              subscriptionClassOf(f.tags) ==
                                              _cls,
                                        )
                                        .toList();
                                if (state.error != null && items.isEmpty) {
                                  return Center(
                                    child: Text(
                                      context.tr(
                                        'Failed to load subscriptions',
                                      ),
                                    ),
                                  );
                                }
                                if (items.isEmpty &&
                                    !state.paging.hasNextPage) {
                                  return Center(
                                    child: Text(switch (_cls) {
                                      SubscriptionClass.tags =>
                                        'No tag subscriptions',
                                      SubscriptionClass.pools =>
                                        'No pool subscriptions',
                                      SubscriptionClass.artists =>
                                        'No artist subscriptions '
                                            '(local Subscribe)',
                                    }),
                                  );
                                }
                                return PullToRefresh(
                                  onRefresh: query.invalidate,
                                  child: GridView.builder(
                                    primary: true,
                                    padding: defaultActionListPadding,
                                    gridDelegate:
                                        SliverGridDelegateWithFixedCrossAxisCount(
                                          crossAxisCount: TileLayout.of(
                                            context,
                                          ).crossAxisCount,
                                          mainAxisSpacing: 8,
                                          crossAxisSpacing: 8,
                                          // §589: text lives on the
                                          // translucent strip inside
                                          // the 1/1.2 post tile; the
                                          // old 0.72 cell clipped it.
                                          childAspectRatio: 1 / 1.2,
                                        ),
                                    itemCount:
                                        items.length +
                                        (state.paging.hasNextPage ? 1 : 0),
                                    itemBuilder: (context, index) {
                                      if (index >= items.length) {
                                        return AutoLoadMoreFooter(
                                          onLoadMore: query.getNextPage,
                                          loading: state.paging.isLoading,
                                          error: state.paging.error,
                                        );
                                      }
                                      return FollowTile(follow: items[index]);
                                    },
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
