import 'package:e1547/client/client.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/topic/topic.dart';
import 'package:flutter/material.dart';

class TopicsPage extends StatelessWidget {
  const TopicsPage({super.key, this.query});

  final QueryMap? query;

  @override
  Widget build(BuildContext context) {
    // Philomena nests topics under forums and has no topic search,
    // so the page shows the forums list instead of e621's topic
    // list (see PhilomenaForumsPage).
    if (isFListHost(context.watch<Client>().host)) {
      return const RouterDrawerEntry<TopicsPage>(child: FListGroupsPage());
    }
    if (isItchHost(context.watch<Client>().host)) {
      return const RouterDrawerEntry<TopicsPage>(child: ItchForumPage());
    }
    if (isPhilomenaHost(context.watch<Client>().host)) {
      return const RouterDrawerEntry<TopicsPage>(child: PhilomenaForumsPage());
    }
    if (isBlueskyHost(context.watch<Client>().host) ||
        isPixivHost(context.watch<Client>().host) ||
        isRedditHost(context.watch<Client>().host) ||
        isAnthroArtHost(context.watch<Client>().host) ||
        isFursuitDbHost(context.watch<Client>().host) ||
        isReadOnlyCustomHostGalleryHost(context.watch<Client>().host) ||
        isWildDreamHost(context.watch<Client>().host) ||
        isSoFurryHost(context.watch<Client>().host)) {
      // Bluesky has no forum.
      return RouterDrawerEntry<TopicsPage>(
        child: AdaptiveScaffold(
          appBar: DefaultAppBar(
            title: Text(context.tr('Topics')),
            actions: [ContextDrawerButton()],
          ),
          drawer: routerDrawerFor(context),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                isRedditHost(context.watch<Client>().host)
                    ? 'Reddit has no forum in the app.'
                    : isAnthroArtHost(context.watch<Client>().host)
                    ? 'anthro.art has no forum in the app.'
                    : isSoFurryHost(context.watch<Client>().host)
                    ? 'SoFurry has no forum in the app.'
                    : isWildDreamHost(context.watch<Client>().host)
                    ? 'WildDream has no forum in the app.'
                    : isTailspaceHost(context.watch<Client>().host)
                    ? 'Tailspace has no forum in the app.'
                    : isFurPicHost(context.watch<Client>().host)
                    ? 'FurPic has no forum in the app.'
                    : isCustomHostGalleryHost(context.watch<Client>().host)
                    ? '${customHostDisplayName(context.watch<Client>().host)} '
                          'has no forum in the app.'
                    : isFursuitDbHost(context.watch<Client>().host)
                    ? 'db.fursuit.me has no forum in the app.'
                    : isPixivHost(context.watch<Client>().host)
                    ? 'Pixiv has no forum.'
                    : 'Bluesky has no forum.',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      );
    }
    return RouterDrawerEntry<TopicsPage>(
      child: FilterControllerProvider(
        create: (_) => TopicFilter(),
        child: ChangeNotifierProvider(
          create: (_) => TopicParamsController(TopicParams.fromQuery(query)),
          child: TopicsHistoryConnector(
            child: AdaptiveScaffold(
              appBar: DefaultAppBar(
                title: Text(context.tr('Topics')),
                actions: [ContextDrawerButton()],
              ),
              floatingActionButton: const TopicSearchFab(),
              drawer: routerDrawerFor(context),
              endDrawer: const TopicListDrawer(),
              body: const TopicList(),
            ),
          ),
        ),
      ),
    );
  }
}
