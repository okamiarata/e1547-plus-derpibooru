import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/environment.dart';
import '../_support/harness.dart';
import '../_support/posts.dart';

/// §425: multiple selection creates a local pool, the
/// created message's View opens it, and it lists in
/// Pools · My Pools.
void main() {
  late TestEnvironment env;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
  });

  tearDownAll(() async => env.dispose());

  setUp(() => LocalPools.instance.debugSeed([]));

  test('§425 local pool keeps selection order, dedupes, round-trips', () async {
    final LocalPool? pool = await LocalPools.instance.create(
      title: '  Weekend  ',
      host: 'https://www.e621.net',
      posts: [samplePost(id: 3), samplePost(id: 2), samplePost(id: 3)],
    );
    expect(pool, isNotNull);
    expect(pool!.title, 'Weekend');
    expect(pool.host, 'e621.net');
    expect(pool.posts.map((post) => post.id), [3, 2]);
    expect(LocalPools.instance.all().single.id, pool.id);

    final LocalPool? restored = LocalPool.fromJson(pool.toJson());
    expect(restored!.title, 'Weekend');
    expect(restored.posts.map((post) => post.id), [3, 2]);

    // NSFW pool hides whole while the switch is off.
    await LocalPools.instance.create(
      title: 'Spicy',
      host: 'e621.net',
      posts: [samplePost(id: 9, rating: Rating.e)],
    );
    expect(LocalPools.instance.all(nsfwHidden: true).length, 1);
    expect(LocalPools.instance.all().length, 2);
  });

  testWidgets('§425 selection + Create local pool, View opens pool', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final List<Post> posts = [
      samplePost(id: 11, preview: 'https://example.invalid/11.jpg'),
      samplePost(id: 12, preview: 'https://example.invalid/12.jpg'),
    ];
    Set<Post>? changed;
    await tester.pumpWidget(
      env.app(
        Scaffold(
          appBar: AppBar(
            actions: [
              PostSelectionQuickSave(
                data: SelectionLayoutData<Post>(
                  selections: posts.toSet(),
                  items: posts,
                  onChanged: (value) => changed = value,
                  child: const SizedBox.shrink(),
                ),
              ),
            ],
          ),
          body: const Center(child: Text('Gallery')),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    expect(find.text('Save to References'), findsOneWidget);
    expect(find.text('Create local pool'), findsOneWidget);
    expect(find.text('Copy links'), findsOneWidget);

    await tester.tap(find.text('Create local pool'));
    await tester.pumpAndSettle();
    expect(find.text('Create local pool'), findsWidgets);
    await tester.enterText(find.byType(TextField).first, 'My test pool');
    await tester.tap(find.widgetWithText(FilledButton, 'Create pool'));
    await tester.pumpAndSettle();

    // Created message with View; selection cleared.
    expect(find.text('Pool created: My test pool'), findsOneWidget);
    expect(find.text('View'), findsOneWidget);
    expect(changed, isEmpty);
    expect(LocalPools.instance.all().single.posts.length, 2);

    await tester.tap(find.text('View'));
    await tester.pumpAndSettle();
    expect(find.byType(LocalPoolPage), findsOneWidget);
    expect(find.text('My test pool'), findsWidgets);
    expect(find.textContaining('2 posts'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('§425 My Pools lists the local pool in a grid', (tester) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await LocalPools.instance.create(
      title: 'Listed pool',
      host: 'e621.net',
      posts: [samplePost(id: 21), samplePost(id: 22)],
    );
    await tester.pumpWidget(env.app(const Scaffold(body: MyLocalPoolsView())));
    await tester.pumpAndSettle();
    expect(find.byType(GridView), findsOneWidget);
    expect(find.text('Listed pool'), findsOneWidget);
    expect(find.textContaining('2 posts'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
