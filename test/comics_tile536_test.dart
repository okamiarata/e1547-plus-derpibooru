import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '_support/environment.dart';
import '_support/harness.dart';

/// §536: Comics section tile is the Home version
/// (ElementTile, strip title/counts, section icon) with
/// its ⋮ in the strip.
void main() {
  late TestEnvironment env;
  late AppStorage storage;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    await CreatorComicsStore.add(
      const CreatorComic(id: 'comic-tile-536', title: 'Tile comic'),
    );
  });

  tearDownAll(() async {
    await env.dispose();
  });

  testWidgets('§536 comics section tile is Home ElementTile with ⋮', (
    tester,
  ) async {
    await tester.pumpWidget(
      env.app(
        const CreatorComicsPage(),
        providers: [
          Provider<AppStorage>.value(value: storage),
          ChangeNotifierProvider<RouterDrawerController>.value(
            value: RouterDrawerController(destinations: const []),
          ),
        ],
      ),
    );
    await env.settle(tester, animating: true);
    expect(find.byType(ElementTile), findsWidgets);
    expect(find.text('Tile comic'), findsOneWidget);
    expect(find.textContaining('0 files · 0 subfolders'), findsOneWidget);
    expect(find.byTooltip('Comic options'), findsOneWidget);
    await tester.tap(find.byTooltip('Comic options'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Mark as'), findsWidgets);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 2));
  });
}
