import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// The home page of a Twitter / X identity: the day's trending
/// topics, via FxTwitter v2 (`/2/trends`).
///
/// Twitter has no "everything" search and no home feed, so the
/// trends list is the discovery surface: tapping a trend runs a
/// Nitter search for it. Pull to refresh reloads the list.
class TwitterTrendsPage extends StatefulWidget {
  const TwitterTrendsPage({super.key});

  @override
  State<TwitterTrendsPage> createState() => _TwitterTrendsPageState();
}

class _TwitterTrendsPageState extends State<TwitterTrendsPage> {
  Client? _client;
  Future<List<TwitterTrend>>? _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final Client client = context.read<Client>();
    if (_client != client) {
      _client = client;
      _future = client.posts.trends();
    }
  }

  void _reload() {
    final Client client = context.read<Client>();
    setState(() => _future = client.posts.trends());
  }

  @override
  Widget build(BuildContext context) {
    return RouterDrawerEntry<TwitterTrendsPage>(
      child: AdaptiveScaffold(
        appBar: DefaultAppBar(
          title: const Center(child: IdentitySwitcherButton()),
          actions: [
            // §1075: login + refresh, like Streaming;
            // trends reload is this page's refresh.
            GalleryLoginRefreshButtons(onRefresh: () async => _reload()),
            const ContextDrawerButton(),
          ],
          ignoreTitlePointer: false,
          showIdentitySwitcher: false,
        ),
        drawer: routerDrawerFor(context),
        body: FutureBuilder<List<TwitterTrend>>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return IconMessage(
                title: Text(
                  'Failed to load trends: ${snapshot.error}',
                  textAlign: TextAlign.center,
                ),
                icon: const Icon(Icons.error_outline),
                action: FilledButton(
                  onPressed: _reload,
                  child: Text(context.tr('Try again')),
                ),
              );
            }
            final List<TwitterTrend> trends = snapshot.data ?? const [];
            if (trends.isEmpty) {
              return IconMessage(
                title: Text(
                  context.tr(
                    'No trends right now. FxTwitter returned an empty list; search still works through Nitter.',
                  ),
                  textAlign: TextAlign.center,
                ),
                icon: const Icon(Icons.trending_up),
                action: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FilledButton(
                      onPressed: _reload,
                      child: Text(context.tr('Try again')),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      children: [
                        for (final String query in const [
                          '#furry',
                          'furry art',
                          '#art',
                        ])
                          ActionChip(
                            label: Text(query),
                            onPressed: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (context) => PostsPage(
                                    params: PostParams(tags: query),
                                  ),
                                ),
                              );
                            },
                          ),
                      ],
                    ),
                  ],
                ),
              );
            }
            return RefreshIndicator(
              onRefresh: () async => _reload(),
              child: ListView.builder(
                padding: defaultActionListPadding,
                itemCount: trends.length,
                itemBuilder: (context, index) {
                  final TwitterTrend trend = trends[index];
                  return ListTile(
                    leading: const Icon(Icons.trending_up),
                    title: Text(trend.name),
                    subtitle: trend.context != null
                        ? Text(trend.context!)
                        : null,
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (context) =>
                              PostsPage(params: PostParams(tags: trend.name)),
                        ),
                      );
                    },
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}
