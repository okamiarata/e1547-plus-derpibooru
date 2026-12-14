import 'package:e1547/app/app.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';
import '../../_support/posts.dart';

/// §314 (Okami 2026-12-13): Comics Timeline splits into
/// Pools / Parents buttons like New Comics, in Feeds and in
/// Gallery; Gallery Timeline and Gallery Comics Timeline are
/// separate entries, and Gallery Timeline shows normal posts
/// only — parents never fill the Pools section.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late TagSubscriptionRepository tags;
  late FollowRepository follows;
  late IdentityRepository identities;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    tags = TagSubscriptionRepository(database: env.sqlite);
    follows = FollowRepository(database: env.sqlite);
    identities = IdentityRepository(env.sqlite);
  });

  tearDownAll(() => env.dispose());

  setUp(() async {
    await env.sqlite.customStatement('DELETE FROM identities_table');
    PaintingBinding.instance.imageCache.clear();
  });

  Post parentPost({required int id, required String title}) => samplePost(
    id: id,
    relationships: const Relationships(
      parentId: null,
      hasChildren: true,
      hasActiveChildren: true,
      children: [101, 102],
    ),
  ).copyWith(description: title, createdAt: DateTime.utc(2026, 12, 5));

  List<Post> mixedPosts() => [
    samplePost(id: 2, pools: [7]).copyWith(
      description: 'Demo Pool Comic',
      createdAt: DateTime.utc(2026, 12, 6),
    ),
    samplePost(id: 3, pools: [7]).copyWith(
      description: 'Demo Pool Comic',
      createdAt: DateTime.utc(2026, 12, 5),
    ),
    parentPost(id: 4, title: 'Demo Parent Comic'),
    samplePost(
      id: 5,
    ).copyWith(description: 'Plain post', createdAt: DateTime.utc(2026, 12, 4)),
  ];

  Future<NewSubmissionsSource> sourceFor(Identity identity) async {
    await follows.add(const FollowRequest(tags: 'wolf'), identity.id);
    return NewSubmissionsSource(
      storage: storage,
      subscriptions: tags,
      identities: identities,
      fetcher:
          ({
            required Identity identity,
            required List<String> tags,
            required int page,
          }) async => mixedPosts(),
    );
  }

  test('comicsTimelineSplit separates pools from parents', () {
    const Identity identity = Identity(
      id: 1,
      host: 'https://e621.net',
      username: null,
      headers: null,
    );
    SourcedPost item(Post post) => (identity: identity, post: post);
    final split = comicsTimelineSplit(mixedPosts().map(item).toList());
    expect(split.pools.length, 1);
    expect(split.pools.single.key, 'pool:7');
    expect(split.pools.single.newPages, 2);
    expect(split.parents.length, 1);
    expect(split.parents.single.key, 'parent:4');
    // Plain posts belong to neither tab.
    expect(
      [...split.pools, ...split.parents].map((g) => g.item.post.id),
      isNot(contains(5)),
    );
  });

  test('galleryTimelinePosts keeps normal posts only', () {
    expect(galleryTimelinePosts(mixedPosts()).map((p) => p.id), [5]);
  });

  test('Gallery and Feeds both have Timeline then Comics Timeline', () {
    final List<String?> paths = [
      for (final destination in rootDestintations) destination.path,
    ];
    expect(
      paths.indexOf('/gallery/comics-timeline'),
      paths.indexOf('/timeline') + 1,
    );
    expect(
      paths.indexOf('/feeds/comics-timeline'),
      paths.indexOf('/feeds/timeline') + 1,
    );
  });

  displayTest('Feeds Comics Timeline switches Pools and Parents', (
    tester,
  ) async {
    final Identity e621 = await identities.add(
      const IdentityRequest(host: 'https://e621.net'),
    );
    final NewSubmissionsSource source = await sourceFor(e621);
    await tester.pumpWidget(
      env.app(
        ComicsTimelinePage(source: source),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester);

    expect(find.text('Pools (1)'), findsOneWidget);
    expect(find.text('Parents (1)'), findsOneWidget);
    // Pools first: pool entry only, no parent, no plain post.
    expect(find.text('Demo Pool Comic'), findsOneWidget);
    expect(find.text('Pool · 2 new pages'), findsOneWidget);
    expect(find.text('Demo Parent Comic'), findsNothing);
    expect(find.text('Plain post'), findsNothing);

    await tester.tap(find.text('Parents (1)'));
    await tester.pumpAndSettle();

    expect(find.text('Demo Parent Comic'), findsOneWidget);
    expect(find.text('Parent · 1 new page'), findsOneWidget);
    expect(find.text('Demo Pool Comic'), findsNothing);
  });

  displayTest('Gallery Comics Timeline is a Pools/Parents grid', (
    tester,
  ) async {
    final Identity e621 = await identities.add(
      const IdentityRequest(host: 'https://e621.net'),
    );
    final NewSubmissionsSource source = await sourceFor(e621);
    await tester.pumpWidget(
      env.app(
        ComicsTimelinePage(
          source: source,
          activeSourceOnly: true,
          activeIdentityId: e621.id,
        ),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester);

    expect(find.text('Comics Timeline'), findsOneWidget);
    expect(find.text('Pools (1)'), findsOneWidget);
    expect(find.text('Parents (1)'), findsOneWidget);
    expect(find.byType(SliverGrid), findsOneWidget);
    expect(find.textContaining('Demo Pool Comic'), findsOneWidget);
    expect(find.textContaining('Demo Parent Comic'), findsNothing);

    await tester.tap(find.text('Parents (1)'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Demo Parent Comic'), findsOneWidget);
    expect(find.textContaining('Demo Pool Comic'), findsNothing);
  });

  displayTest('Gallery Timeline shows normal posts, no Pools button', (
    tester,
  ) async {
    final IdentityClient identityClient = IdentityClient(database: env.sqlite);
    await identityClient.activate(env.client.identity.id);
    await tester.pumpWidget(
      env.app(
        Scaffold(
          body: GalleryTimelinePosts(
            state: PagingState(
              pages: [mixedPosts()],
              keys: const [1],
              hasNextPage: false,
            ),
            fetchNextPage: () {},
            onRefresh: () async {},
          ),
        ),
        providers: [
          ChangeNotifierProvider<IdentityClient>.value(value: identityClient),
        ],
      ),
    );
    for (int i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.byType(SegmentedButton<int>), findsNothing);
    expect(find.textContaining('Pools'), findsNothing);
    expect(find.textContaining('Parents'), findsNothing);
    expect(find.text('Plain post'), findsOneWidget);
    expect(find.text('Demo Pool Comic'), findsNothing);
    expect(find.text('Demo Parent Comic'), findsNothing);
    // Unmount: the timeline tile keeps in-flight requests
    // open and would hang teardown (same note as §232).
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
