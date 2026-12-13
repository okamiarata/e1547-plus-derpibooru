import 'package:e1547/app/app.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/identity/identity.dart';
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

/// §233 (Okami 2026-12-13): Comics Timeline showed the
/// normal Timeline — every pool page as a feed post. It must
/// show pools: one entry per pool/comic.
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

  test('comicsTimelinePools groups pages by pool', () {
    const Identity identity = Identity(
      id: 1,
      host: 'https://e621.net',
      username: null,
      headers: null,
    );
    SourcedPost item(Post post) => (identity: identity, post: post);
    final groups = comicsTimelinePools([
      item(samplePost(id: 2, pools: [7])),
      item(samplePost(id: 3, pools: [7])),
      item(samplePost(id: 4, pools: [8])),
      item(samplePost(id: 5)),
    ]);
    expect(groups.length, 2);
    expect(groups.first.item.post.id, 2);
    expect(groups.first.newPages, 2);
    expect(groups.last.item.post.id, 4);
    expect(groups.last.newPages, 1);
  });

  displayTest('Comics Timeline shows pools, not normal posts', (tester) async {
    final Identity e621 = await identities.add(
      const IdentityRequest(host: 'https://e621.net'),
    );
    await follows.add(const FollowRequest(tags: 'wolf'), e621.id);
    final NewSubmissionsSource source = NewSubmissionsSource(
      storage: storage,
      subscriptions: tags,
      identities: identities,
      fetcher:
          ({
            required Identity identity,
            required List<String> tags,
            required int page,
          }) async => [
            samplePost(id: 2, pools: [7]).copyWith(
              description: 'Demo Comic',
              createdAt: DateTime.utc(2026, 12, 5),
            ),
            samplePost(id: 3, pools: [7]).copyWith(
              description: 'Demo Comic',
              createdAt: DateTime.utc(2026, 12, 4),
            ),
            samplePost(id: 5).copyWith(
              description: 'Plain post',
              createdAt: DateTime.utc(2026, 12, 3),
            ),
          ],
    );
    await tester.pumpWidget(
      env.app(
        ComicsTimelinePage(source: source),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester);

    expect(find.text('Comics Timeline'), findsOneWidget);
    // One pool entry for both pages, plain post excluded.
    expect(find.text('Demo Comic'), findsOneWidget);
    expect(find.text('Pool · 2 new pages'), findsOneWidget);
    expect(find.text('Plain post'), findsNothing);
    // Not the normal Timeline tile.
    expect(find.byType(PostFeedTile), findsNothing);
  });
}
