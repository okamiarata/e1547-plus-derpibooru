import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';

class FavPage extends StatelessWidget {
  const FavPage({super.key});

  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    // §1364: a guest client captured before sign-in
    // must not paint the anonymous dead page under
    // the named active identity the header shows
    // (Okami Hanime Gallery, SessionSave saved).
    final Identity activeIdentity = context.watch<IdentityClient>().identity;
    final String? username = effectiveFavouritesUsername(
      clientUsername: client.identity.username,
      clientHost: client.identity.host,
      identityUsername: activeIdentity.username,
      identityHost: activeIdentity.host,
    );
    return RouterDrawerEntry<FavPage>(
      child: username == null
          ? AdaptiveScaffold(
              appBar: DefaultAppBar(title: Text(context.tr('Favorites'))),
              body: IconMessage(
                icon: Icon(Icons.person_search),
                title: Text(
                  context.tr('Favorites are unavailable for anonymous users'),
                ),
              ),
            )
          : FilterControllerProvider<PostFilter, Post>(
              create: (_) => FavoritePostFilter(client),
              keys: (_) => [client],
              child: ChangeNotifierProvider(
                key: ValueKey('favs-params-${client.identity.id}'),
                create: (_) => PostParamsController(
                  initial: PostParams(tags: 'fav:$username'),
                ),
                child: ChangeNotifierProvider(
                  key: ValueKey('favs-type-${client.identity.id}'),
                  create: (_) => GalleryContentTypeController(),
                  child: PostPageHistoryConnector(
                    child: PostPageQueryBuilder(
                      builder: (context, state, query) => SelectionLayout<Post>(
                        items: state.data?.pages.expand((p) => p).toList(),
                        keyOf: (post) => post.id,
                        child: AdaptiveScaffold(
                          appBar: const PostSelectionAppBar(
                            child: PostPageAppBar(),
                          ),
                          floatingActionButton: const PostsPageFab(),
                          drawer: routerDrawerFor(context),
                          endDrawer: ContextDrawer(
                            title: Text(context.tr('Posts')),
                            children: [
                              const FavoriteOrderSwitch(),
                              const Divider(),
                              const DrawerDenySwitch(),
                              DrawerTagCounter(
                                posts: state.data?.pages
                                    .expand((p) => p)
                                    .toList(),
                                error: state.error,
                              ),
                            ],
                          ),
                          body: ChangeNotifierProvider(
                            key: ValueKey('favs-reading-${client.identity.id}'),
                            create: (_) => MangaReadingFilterController(),
                            child: Column(
                              children: [
                                if (isPixivHost(client.identity.host))
                                  const PixivFavouriteTagsBar(),
                                const GalleryContentTypeBar(),
                                Expanded(
                                  child: LimitedWidthLayout(
                                    child: ListenableBuilder(
                                      listenable: context
                                          .watch<Settings>()
                                          .tileSize,
                                      builder: (context, child) => TileLayout(
                                        tileSize: context
                                            .watch<Settings>()
                                            .tileSize
                                            .value,
                                        child: const MangaReadingBody(
                                          child: PostList(),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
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

class FavoriteOrderSwitch extends StatelessWidget {
  const FavoriteOrderSwitch({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PostParamsController>();
    final tags = TagMap(controller.value.tags);
    final order = tags['order'];
    final addedOrder = order == null || order == 'fav';
    return SwitchListTile(
      secondary: const Icon(Icons.sort),
      title: Text(context.tr('Favorite order')),
      subtitle: Text(addedOrder ? 'added order' : 'id order'),
      value: addedOrder,
      onChanged: (value) {
        final next = TagMap(controller.value.tags);
        if (value) {
          next.remove('order');
        } else {
          next['order'] = PostOrder.newest.value;
        }
        controller.update((p) => p.copyWith(tags: next.toString()));
      },
    );
  }
}

/// Pixiv favourite tags in Favorites (Okami, 2026-12-10):
/// the tags the user organizes bookmarks under, shown as
/// selectable entries above the bookmarks grid — the same
/// adaptation other sources use for pools/folders. Tapping a
/// tag filters Favorites to bookmarks under it
/// (`fav:<user> favtag:<tag>`); "All favourites" clears the
/// filter. A load failure never blocks the bookmarks grid.
class PixivFavouriteTagsBar extends StatefulWidget {
  const PixivFavouriteTagsBar({super.key});

  @override
  State<PixivFavouriteTagsBar> createState() => _PixivFavouriteTagsBarState();
}

class _PixivFavouriteTagsBarState extends State<PixivFavouriteTagsBar> {
  List<PixivFavouriteTag> _tags = const [];
  bool _started = false;
  bool _failed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  Future<void> _load() async {
    final Client client = context.read<Client>();
    final int? userId =
        pixivUserIdFromSession(client.identity.headers) ??
        int.tryParse(client.identity.username ?? '');
    if (userId == null || !hasPixivSession(client.identity.headers)) {
      // Favourite tags are the signed-in user's own; without a
      // session there is nothing honest to list.
      if (mounted) setState(() => _failed = true);
      return;
    }
    try {
      final List<PixivFavouriteTag> tags = await fetchPixivFavouriteTags(
        client.dio,
        userId,
      );
      if (!mounted) return;
      setState(() => _tags = tags);
    } on Object {
      if (!mounted) return;
      setState(() => _failed = true);
    }
  }

  void _select(String? token) {
    final PostParamsController controller = context
        .read<PostParamsController>();
    final List<String> kept = (controller.value.tags ?? '')
        .split(RegExp(r'\s+'))
        .where(
          (t) =>
              t.isNotEmpty &&
              !t.startsWith('favtag:') &&
              !t.startsWith('favtagp:'),
        )
        .toList();
    controller.update((p) => p.copyWith(tags: [...kept, ?token].join(' ')));
  }

  @override
  Widget build(BuildContext context) {
    if (_failed || _tags.isEmpty) return const SizedBox.shrink();
    final String current =
        context.watch<PostParamsController>().value.tags ?? '';
    final String? selected = RegExp(
      r'(?:^|\s)(favtagp?:[^\s]+)',
    ).firstMatch(current)?.group(1);
    return HorizontalWheelScrollView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Row(
        children: [
          CenteredChoiceChip(
            icon: Icons.favorite,
            iconSize: 16,
            label: context.tr('All favourites'),
            selected: selected == null,
            onSelected: (_) => _select(null),
          ),
          for (final PixivFavouriteTag tag in _tags) ...[
            const SizedBox(width: 8),
            CenteredChoiceChip(
              icon: tag.private ? Icons.lock : Icons.sell,
              iconSize: 16,
              label: tag.count > 0 ? '${tag.tag} (${tag.count})' : tag.tag,
              selected: selected == tag.token,
              onSelected: (_) => _select(tag.token),
            ),
          ],
        ],
      ),
    );
  }
}
