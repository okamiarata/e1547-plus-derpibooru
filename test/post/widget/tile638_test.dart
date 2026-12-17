import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';
import '../../_support/posts.dart';

void main() {
  setUpAll(initializeTestApp);

  late TestEnvironment env;

  setUp(() async => env = await TestEnvironment.start());

  tearDown(() => env.dispose());

  Future<void> pumpTile(
    WidgetTester tester, {
    required VoidCallback onTap,
    int id = 7,
  }) async {
    await tester.pumpWidget(
      env.app(
        Provider<AppStorage>.value(
          value: env.client.storage,
          child: Scaffold(
            body: Center(
              child: SizedBox(
                width: 200,
                height: 200,
                child: PostTile(
                  post: samplePost(id: id),
                  onTap: onTap,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  displayTest('§638 guest tile: bookmark bubble only, no empty like circle', (
    tester,
  ) async {
    int opened = 0;
    await pumpTile(tester, onTap: () => opened++);

    expect(find.byIcon(Icons.favorite_border), findsNothing);
    expect(find.byIcon(Icons.bookmark_border), findsOneWidget);

    await tester.tap(find.byIcon(Icons.bookmark_border));
    await env.settle(tester);
    expect(opened, 0);
    expect(find.byIcon(Icons.bookmark), findsOneWidget);
    expect(find.text('Bookmarked locally'), findsOneWidget);
    // Franja §638: título/artista y burbujas + / ⋮.
    expect(find.textContaining('Post #7'), findsOneWidget);
    expect(find.text('uploader'), findsOneWidget);
    expect(find.byIcon(Icons.add), findsOneWidget);
    expect(find.byIcon(Icons.more_vert), findsOneWidget);
    // §649: + / ⋮ on the translucent strip wear no bubble;
    // the top bookmark bubble stays.
    for (final IconData icon in <IconData>[Icons.add, Icons.more_vert]) {
      expect(
        find.ancestor(
          of: find.byIcon(icon),
          matching: find.byWidgetPredicate(
            (Widget w) => w is Material && w.shape is CircleBorder,
          ),
        ),
        findsNothing,
      );
      expect(tester.getSize(find.byIcon(icon)), const Size(20, 20));
    }
    expect(
      find.ancestor(
        of: find.byIcon(Icons.bookmark),
        matching: find.byWidgetPredicate(
          (Widget w) => w is Material && w.shape is CircleBorder,
        ),
      ),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 3));
  });

  group('signed', () {
    setUp(() async {
      await env.dispose();
      env = await TestEnvironment.start(
        credentials: const Credentials(username: 'tester', password: 'key'),
      );
    });

    displayTest('§638 signed tile: like + bookmark bubbles, tap never opens', (
      tester,
    ) async {
      int opened = 0;
      await pumpTile(tester, onTap: () => opened++, id: 8);

      expect(find.byIcon(Icons.favorite_border), findsOneWidget); // §649 outline until liked
      expect(find.byIcon(Icons.bookmark_border), findsOneWidget);

      // Menú + guardar, sin abrir el post.
      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();
      expect(find.text('Save to References'), findsOneWidget);
      expect(find.text('Save as YCH'), findsOneWidget);
      expect(find.text('Save as Art Trade'), findsOneWidget);
      expect(find.text('Save as Commission'), findsOneWidget);
      expect(find.text('Save as Artwork'), findsOneWidget);
      expect(find.text('Save as Fan Art'), findsOneWidget);
      expect(find.text('Save as Music / Video'), findsOneWidget);
      expect(find.text('Save as Writing'), findsOneWidget);
      expect(find.text('Save as Crafting'), findsOneWidget);
      expect(find.text('Save as Photography'), findsOneWidget);
      expect(find.textContaining('Mixed'), findsWidgets);
      expect(find.text('Create new Creator category…'), findsOneWidget);
      expect(find.text('Save to Comics'), findsNWidgets(2));
      expect(find.text('Add to Wishlist/Services'), findsOneWidget);
      expect(find.text('Copy link'), findsOneWidget);
      expect(opened, 0);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      // Menú ⋮ opciones, sin abrir el post.
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      expect(find.text('Share'), findsOneWidget);
      expect(find.text('Export'), findsOneWidget);
      expect(find.text('Browse'), findsOneWidget);
      expect(find.text('Copy URL'), findsOneWidget);
      expect(opened, 0);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.favorite_border));
      await env.settle(tester);
      expect(opened, 0);
    });
  });

  displayTest('§638 pool tile Subscribe bubble white to accent, no open', (
    tester,
  ) async {
    int opened = 0;
    await tester.pumpWidget(
      env.app(
        Provider<AppStorage>.value(
          value: env.client.storage,
          child: Scaffold(
            body: TileLayout(
              child: SizedBox(
                width: 200,
                child: PoolTile(
                  pool: Pool(
                    id: 638,
                    name: 'a_pool',
                    createdAt: DateTime(2000),
                    updatedAt: DateTime(2000),
                    description: '',
                    postIds: const [],
                    postCount: 3,
                    active: true,
                  ),
                  onPressed: () => opened++,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final Finder bubble = find.byIcon(Icons.person_add_alt_1);
    expect(bubble, findsOneWidget);
    expect(tester.widget<Icon>(bubble).color, Colors.white);

    await tester.tap(bubble);
    await env.settle(tester);
    expect(opened, 0);
    final Finder subscribed = find.byIcon(Icons.person_remove_alt_1);
    expect(subscribed, findsOneWidget);
    expect(tester.widget<Icon>(subscribed).color, isNot(Colors.white));
    expect(find.text('Subscribed locally'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });
}
