import 'package:e1547/app/app.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';
import '../../_support/posts.dart';

/// §232 (Okami 2026-12-13): no separate Subscribed Timeline
/// — the Gallery timelines already show subscriptions. The
/// original Gallery Timeline gains a Pools column beside
/// its Posts column, both in Timeline format, never a mixed
/// grid.
void main() {
  setUpAll(initializeTestApp);

  test('there is no Subscribed Timeline destination', () {
    expect(
      rootDestintations.map((d) => d.path),
      isNot(contains('/gallery/subscribed-timeline')),
    );
    expect(
      rootDestintations.whereType<NamedRouterDrawerDestination>().map(
        (d) => d.name,
      ),
      isNot(contains('Subscribed Timeline')),
    );
  });

  test('galleryTimelineColumns separates posts from pools', () {
    final columns = galleryTimelineColumns([
      samplePost(),
      samplePost(id: 2, pools: [7]),
      samplePost(id: 3, pools: [7]),
      samplePost(
        id: 4,
        tags: const {
          'general': ['comic:demo'],
        },
      ),
    ]);
    expect(columns.posts.map((p) => p.id), [1]);
    // One entry per pool/comic: its newest page only.
    expect(columns.pools.map((p) => p.id), [2, 4]);
  });

  displayTest('Gallery Timeline shows Posts and Pools columns', (tester) async {
    final TestEnvironment env = await TestEnvironment.start();
    addTearDown(env.dispose);
    final List<Post> page = [
      samplePost().copyWith(
        description: 'Plain timeline post',
        createdAt: DateTime.utc(2026, 12, 5),
      ),
      samplePost(id: 2, pools: [7]).copyWith(
        description: 'Pool page newest',
        createdAt: DateTime.utc(2026, 12, 4),
      ),
      samplePost(id: 3, pools: [7]).copyWith(
        description: 'Pool page older',
        createdAt: DateTime.utc(2026, 12, 3),
      ),
    ];
    final IdentityClient identities = IdentityClient(database: env.sqlite);
    await identities.activate(env.client.identity.id);
    await tester.pumpWidget(
      env.app(
        Scaffold(
          body: GalleryTimelineColumns(
            state: PagingState(
              pages: [page],
              keys: const [1],
              hasNextPage: false,
            ),
            fetchNextPage: () {},
            onRefresh: () async {},
          ),
        ),
        providers: [
          ChangeNotifierProvider<IdentityClient>.value(value: identities),
        ],
      ),
    );
    // Manual pumps: env.settle waits on in-flight requests
    // the tile keeps open and hangs this test.
    for (int i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('Posts'), findsOneWidget);
    expect(find.text('Pools'), findsOneWidget);
    // Timeline format in both columns, not the grid.
    // Posts column is the Timeline tile; Pools column is a
    // pool entry (§233), not a normal post tile.
    expect(find.byType(PostFeedTile), findsOneWidget);
    expect(find.text('Pool · Pages'), findsOneWidget);
    expect(find.byType(PostTile), findsNothing);
    expect(find.byType(GridView), findsNothing);
    // The pool shows once, by its newest page.
    expect(find.text('Pool page newest'), findsOneWidget);
    expect(find.text('Pool page older'), findsNothing);
    // Real columns: post in the left half, pool in the right
    // half of the 800-wide test surface.
    expect(
      tester.getCenter(find.text('Plain timeline post')).dx,
      lessThan(400),
    );
    expect(
      tester.getCenter(find.text('Pool page newest')).dx,
      greaterThan(400),
    );
    expect(
      tester.getCenter(find.text('Posts')).dx,
      lessThan(tester.getCenter(find.text('Pools')).dx),
    );
  });
}
