import 'dart:async';

import 'package:e1547/app/app.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';
import '../../_support/posts.dart';

/// Widget tests for dedicated build 3, Part 3 (New Submissions):
/// the feeds-mode Timeline page (grid with the source header,
/// Manage Subscriptions button), the manage page (add/remove,
/// per-tag toggle default OFF), and the main feed's ON-toggle
/// filtering. Post fetching is stubbed; no network.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late TagSubscriptionRepository tags;
  late FollowRepository follows;
  late IdentityRepository identities;
  late IdentityClient identityClient;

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
    identityClient = IdentityClient(database: env.sqlite);
  });

  tearDownAll(() => env.dispose());

  setUp(() async {
    // Each test starts with no sources, follows or toggles —
    // the sqlite database is shared across this file.
    await env.sqlite.customStatement('DELETE FROM identities_table');
    PaintingBinding.instance.imageCache.clear();
  });

  Widget wrap(Widget page) => env.app(
    page,
    providers: [
      Provider<AppStorage>.value(value: storage),
      ChangeNotifierProvider<IdentityClient>.value(value: identityClient),
    ],
  );

  /// Waits until [isSettled] is true (or the rounds run out):
  /// `env.settle` only tracks HTTP `_inFlight`, not Drift
  /// writes — a test waiting on a repository write must pump
  /// until the finder (or the row) shows it.
  Future<void> pumpUntil(
    WidgetTester tester,
    FutureOr<bool> Function() isSettled,
  ) async {
    await tester.runAsync(() async {
      for (int i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (await isSettled()) break;
      }
    });
    await tester.pump();
  }

  /// A stub source answering with [byHost] (host -> posts),
  /// through the real repositories on the test database — so
  /// the page under test reads the seeded follows and toggles.
  NewSubmissionsSource stubSource(Map<String, List<Post>> byHost) {
    return NewSubmissionsSource(
      storage: storage,
      subscriptions: tags,
      identities: identities,
      fetcher:
          ({
            required Identity identity,
            required List<String> tags,
            required int page,
          }) async => byHost[identity.host] ?? const [],
    );
  }

  Future<Identity> seedSource(
    String host, {
    List<String> subscriptionTags = const ['wolf'],
  }) async {
    final Identity identity = await identities.add(IdentityRequest(host: host));
    for (final String tag in subscriptionTags) {
      await follows.add(FollowRequest(tags: tag), identity.id);
    }
    return identity;
  }

  displayTest('the page shows every source in a grid with its header', (
    tester,
  ) async {
    final Identity derpibooru = await seedSource('https://derpibooru.org');
    final Identity e621 = await seedSource(
      'https://e621.net',
      subscriptionTags: ['jack'],
    );
    await tester.pumpWidget(
      wrap(
        NewSubmissionsPage(
          source: stubSource({
            'https://derpibooru.org': [
              samplePost().copyWith(createdAt: DateTime.utc(2026, 12, 5)),
            ],
            'https://e621.net': [
              samplePost(id: 9).copyWith(createdAt: DateTime.utc(2026, 12, 4)),
            ],
          }),
        ),
      ),
    );
    await env.settle(tester);

    expect(find.text('New Submissions'), findsOneWidget);
    expect(find.text('Manage Subscriptions'), findsOneWidget);
    // The source header above each item: the source name in
    // gray text (the icon is the favicon, loaded by
    // SiteFavicon — no text to assert on it).
    expect(find.text('derpibooru.org'), findsOneWidget);
    expect(find.text('e621.net'), findsOneWidget);
    // Both posts are in the grid (newest first).
    expect(find.byType(PostTile), findsNWidgets(2));
    expect(derpibooru.id, isNotNull);
    expect(e621.id, isNotNull);
  });

  displayTest('no subscriptions shows the empty state', (tester) async {
    await tester.pumpWidget(wrap(NewSubmissionsPage(source: stubSource({}))));
    await env.settle(tester);

    expect(find.text('No subscriptions yet'), findsOneWidget);
    expect(find.text('Manage Subscriptions'), findsOneWidget);
    expect(find.byType(PostTile), findsNothing);
  });

  displayTest('Manage Subscriptions opens from the page', (tester) async {
    await seedSource('https://derpibooru.org');
    await tester.pumpWidget(wrap(NewSubmissionsPage(source: stubSource({}))));
    await env.settle(tester);

    await tester.tap(find.text('Manage Subscriptions'));
    await env.settle(tester);

    expect(find.byType(TagSubscriptionsManagePage), findsOneWidget);
    expect(find.text('derpibooru.org'), findsOneWidget);
  });

  group('TagSubscriptionsManagePage', () {
    displayTest('the toggle defaults OFF and flips to ON', (tester) async {
      final Identity identity = await seedSource('https://derpibooru.org');
      await tester.pumpWidget(wrap(const TagSubscriptionsManagePage()));
      await env.settle(tester);

      await tester.tap(find.text('derpibooru.org'));
      await env.settle(tester);

      expect(
        find.ancestor(of: find.text('wolf'), matching: find.byType(ListTile)),
        findsOneWidget,
      );
      expect(find.text('New Submissions only'), findsOneWidget);
      expect(
        await tags.isAddToFeed(identityId: identity.id, tag: 'wolf'),
        isFalse,
      );

      await tester.tap(find.byType(Switch));
      await pumpUntil(
        tester,
        () async => find.text('Also in the main feed').evaluate().isNotEmpty,
      );

      expect(find.text('Also in the main feed'), findsOneWidget);
      expect(
        await tags.isAddToFeed(identityId: identity.id, tag: 'wolf'),
        isTrue,
      );
    });

    displayTest('adding and removing a subscription', (tester) async {
      final Identity identity = await seedSource('https://derpibooru.org');
      await tester.pumpWidget(wrap(const TagSubscriptionsManagePage()));
      await env.settle(tester);

      await tester.tap(find.text('derpibooru.org'));
      await env.settle(tester);

      await tester.enterText(find.byType(TextField), 'jack');
      await tester.tap(find.text('Subscribe'));
      await pumpUntil(
        tester,
        () async => find
            .ancestor(of: find.text('jack'), matching: find.byType(ListTile))
            .evaluate()
            .isNotEmpty,
      );
      expect(
        find.ancestor(of: find.text('jack'), matching: find.byType(ListTile)),
        findsOneWidget,
      );
      expect(
        (await tags.all())
            .where((s) => s.identityId == identity.id)
            .map((s) => s.tag)
            .toSet(),
        {'wolf', 'jack'},
      );

      // Remove 'jack' again: the delete button of its row.
      final Finder jackTile = find.ancestor(
        of: find.text('jack'),
        matching: find.byType(ListTile),
      );
      await tester.tap(
        find.descendant(of: jackTile, matching: find.byIcon(Icons.delete)),
      );
      await pumpUntil(
        tester,
        () async => find
            .ancestor(of: find.text('jack'), matching: find.byType(ListTile))
            .evaluate()
            .isEmpty,
      );
      expect(find.text('jack'), findsNothing);
      expect(
        find.ancestor(of: find.text('wolf'), matching: find.byType(ListTile)),
        findsOneWidget,
      );
    });

    displayTest('a spaced artist+tags subscription is accepted', (
      tester,
    ) async {
      await seedSource('https://derpibooru.org');
      await tester.pumpWidget(wrap(const TagSubscriptionsManagePage()));
      await env.settle(tester);

      await tester.tap(find.text('derpibooru.org'));
      await env.settle(tester);

      // §452: combined artist+tags, one subscription.
      await tester.enterText(find.byType(TextField), 'artist:okami animated');
      await tester.tap(find.text('Subscribe'));
      await env.settle(tester);

      expect(find.text('Use a single tag, no spaces.'), findsNothing);
      expect(
        (await tags.all()).map((s) => s.tag),
        containsAll(<String>['wolf', 'artist:okami animated']),
      );
    });
  });

  group('the main feed respects the toggle', () {
    displayTest('ON-tag items show, OFF-tag items do not', (tester) async {
      final Identity derpibooru = await seedSource('https://derpibooru.org');
      final Identity e621 = await seedSource(
        'https://e621.net',
        subscriptionTags: ['jack'],
      );
      await tags.setAddToFeed(identityId: e621.id, tag: 'jack', value: true);
      final NewSubmissionsSource source = stubSource({
        'https://derpibooru.org': [samplePost()],
        'https://e621.net': [samplePost(id: 9)],
      });
      await tester.pumpWidget(wrap(FeedsPage(tagSource: source)));
      await env.settle(tester);

      // The ON-tag post is in the stream as a card; the OFF-tag
      // post never leaks into it.
      expect(find.text('Post 9'), findsOneWidget);
      expect(find.text('Post 1'), findsNothing);
      expect(derpibooru.id, isNotNull);
    });

    displayTest('nothing toggled on means no tag items', (tester) async {
      await seedSource('https://derpibooru.org');
      final NewSubmissionsSource source = stubSource({
        'https://derpibooru.org': [samplePost()],
      });
      await tester.pumpWidget(wrap(FeedsPage(tagSource: source)));
      await env.settle(tester);

      expect(find.text('Post 1'), findsNothing);
      expect(find.text('No feeds yet'), findsOneWidget);
    });
  });

  displayTest('tapping a tag card opens the in-app post detail', (
    tester,
  ) async {
    final Post post = samplePost(id: 7).copyWith(
      description: 'A sunset piece.',
      createdAt: DateTime.utc(2026, 12, 5),
    );
    final FeedItem item = tagPostToFeedItem(
      post,
      const Identity(
        id: 1,
        host: 'https://derpibooru.org',
        username: null,
        headers: null,
      ),
    );
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: FeedItemCard(
            item: item,
            resolveLink:
                (
                  String link, {
                  String? furAffinityCookie,
                  String? tailspaceCookie,
                }) async => PublicationLinkResolved(
                  post: post,
                  host: 'derpibooru.org',
                  kind: 'philomena',
                ),
          ),
        ),
      ),
    );
    await env.settle(tester);

    expect(find.text('A sunset piece.'), findsOneWidget);
    await tester.tap(find.text('A sunset piece.'));
    await env.settle(tester);

    expect(find.byType(PostDetail), findsOneWidget);
  });

  displayTest('Tailspace update offers exact post or pool', (tester) async {
    // Activate a fake-host identity only: seeding a real
    // Tailspace identity would make the cross-source route build
    // a live Tailspace client in this widget test.
    await tester.runAsync(() async {
      final Identity fakeIdentity = await identities.add(
        IdentityRequest(host: env.client.identity.host),
      );
      await identityClient.activate(fakeIdentity.id);
    });
    final Post post = samplePost(id: 6056).copyWith(
      description: 'A Tale of Tails - Chapter 8\n\n161 pages',
      createdAt: DateTime.utc(2026, 12, 8),
    );
    const FeedItem item = FeedItem(
      title: 'A Tale of Tails - Chapter 8',
      link: 'https://tailspace.com/c/A%20Tale%20of%20Tails#page-pageNew',
      summary: 'Comic update',
      feedTitle: 'Tailspace feed',
      feedUrl: 'tailspace://feed',
    );
    final List<String> resolvedLinks = [];
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: FeedItemCard(
            item: item,
            resolveLink:
                (
                  String link, {
                  String? furAffinityCookie,
                  String? tailspaceCookie,
                }) async {
                  resolvedLinks.add(link);
                  return PublicationLinkResolved(
                    post: post,
                    host: 'tailspace.com',
                    kind: 'tailspace',
                  );
                },
          ),
        ),
      ),
    );
    await env.settle(tester);
    await tester.tap(find.text('Comic update'));
    await tester.pumpAndSettle();
    expect(find.text('Open post'), findsOneWidget);
    expect(find.text('Open pool'), findsOneWidget);

    await tester.tap(find.text('Open post'));
    await env.settle(tester);
    expect(resolvedLinks.single, item.link);
    expect(find.byType(PostDetail), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Comic update'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open pool'));
    await pumpUntil(
      tester,
      () async =>
          resolvedLinks.length == 2 &&
          find.byType(TailspacePoolReaderPage).evaluate().isNotEmpty,
    );
    expect(resolvedLinks.last, 'https://tailspace.com/c/A%20Tale%20of%20Tails');
    expect(find.byType(TailspacePoolReaderPage), findsOneWidget);
  });
}
