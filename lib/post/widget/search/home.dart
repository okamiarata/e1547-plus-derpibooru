import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';
import 'package:flutter_sub/flutter_sub.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    if (context.watch<Settings>().noSourceSelected.value) {
      return Scaffold(
        appBar: DefaultAppBar(title: Text(context.tr('Gallery'))),
        drawer: routerDrawerFor(context),
        body: SourceEmptyState(
          icon: Icons.source,
          title: context.tr('No source selected'),
          message:
              'Add a source to browse posts here. '
              'Nothing is selected until you choose one.',
          buttonLabel: 'Add account / source',
          onPressed: () => showAddSourceSheet(context),
        ),
      );
    }
    final client = context.watch<Client>();
    final String storedHomeTags = client.traits.value.homeTags;
    // Existing Tailspace identities were created with empty
    // home tags, which read merged browse defaults instead of
    // the sectioned index and made Home look like Hot.
    final String homeTags =
        isTailspaceHost(client.identity.host) && storedHomeTags.trim().isEmpty
        ? 'tailspace:home'
        : storedHomeTags;
    // Twitter has no home feed and no "everything" search: the
    // home page is the trends list (tapping one searches it).
    if (isTwitterHost(client.identity.host)) {
      return const TwitterTrendsPage();
    }
    return RouterDrawerEntry<HomePage>(
      child: FilterControllerProvider(
        create: (_) => PostFilter(client),
        keys: (_) => [client],
        child: ChangeNotifierProvider(
          // §653: per source/account/mode/panel/tab —
          // switching source restores that source's
          // home query and chip atomically.
          key: ValueKey('home-params-${client.identity.id}'),
          create: (_) =>
              PostParamsController(initial: PostParams(tags: homeTags)),
          builder: (context, _) => ChangeNotifierProvider(
            key: ValueKey('home-type-${client.identity.id}'),
            create: (_) => GalleryContentTypeController(
              galleryContentTypeFromTags(homeTags),
            ),
            child: SubValueListener(
              listenable: context.watch<PostParamsController>(),
              listener: (PostParams value) => client.traits.value = client
                  .traits
                  .value
                  .copyWith(homeTags: value.tags ?? ''),
              builder: (context, _) => PostPageHistoryConnector(
                child: PostPageQueryBuilder(
                  builder: (context, state, query) => SelectionLayout<Post>(
                    items: state.data?.pages.expand((p) => p).toList(),
                    keyOf: (post) => post.id,
                    child: AdaptiveScaffold(
                      appBar: const PostSelectionAppBar(
                        child: DefaultAppBar(
                          // The title IS the switcher here, so the
                          // app-bar action is turned off and the title
                          // must receive taps.
                          title: Center(child: IdentitySwitcherButton()),
                          actions: [
                            // §709: search bubble below.
                            // §1075: login + refresh, like
                            // Streaming.
                            GalleryLoginRefreshButtons(),
                            IwiftpFolderButton(),
                            GalleryQuiltToggleButton(),
                            ContextDrawerButton(),
                          ],
                          ignoreTitlePointer: false,
                          showIdentitySwitcher: false,
                        ),
                      ),
                      floatingActionButton: const PostsPageFab(),
                      drawer: routerDrawerFor(context),
                      endDrawer: ContextDrawer(
                        title: Text(context.tr('Posts')),
                        children: [
                          const DrawerDenySwitch(),
                          DrawerTagCounter(
                            posts: state.data?.pages.expand((p) => p).toList(),
                            error: state.error,
                          ),
                        ],
                      ),
                      body: ChangeNotifierProvider(
                        key: ValueKey('home-reading-${client.identity.id}'),
                        create: (_) => MangaReadingFilterController(),
                        child: Column(
                          children: [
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
      ),
    );
  }
}
