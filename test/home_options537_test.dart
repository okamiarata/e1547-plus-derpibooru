import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '_support/environment.dart';
import '_support/harness.dart';

/// §537/§538: Fiction Home tiles (Stories, Comics, Lore,
/// Missions/Quests) carry their ⋮ options in the strip.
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
    await CharacterRepository(
      database: env.sqlite,
    ).insertStory(CharacterStory(title: 'Home story'));
    await CreatorComicsStore.add(
      const CreatorComic(
        id: 'fiction-home-comic-538',
        title: 'Home comic',
        scope: 'fiction',
      ),
    );
    await StudioRepository(database: env.sqlite).insertLoreEntry(
      LoreEntry(
        title: 'Home lore',
        blocks: [JournalBlock.text('Lore body.')],
      ),
    );
    await StudioRepository(database: env.sqlite).insertTask(
      StudioTask(title: 'Home mission', scope: StudioTaskScope.missions),
    );
  });

  tearDownAll(() async {
    await env.dispose();
  });

  testWidgets('§537/§538 Fiction Home tiles have ⋮ options', (tester) async {
    tester.view.physicalSize = const Size(400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      env.app(
        const CharactersHomePage(),
        providers: [
          Provider<AppStorage>.value(value: storage),
          ChangeNotifierProvider<RouterDrawerController>.value(
            value: RouterDrawerController(destinations: const []),
          ),
        ],
      ),
    );
    await env.settle(tester, animating: true);
    expect(find.text('Home story'), findsOneWidget);
    expect(find.byTooltip('Story options'), findsOneWidget);
    expect(find.text('Home comic'), findsOneWidget);
    expect(find.byTooltip('Comic options'), findsOneWidget);
    expect(find.text('Home lore'), findsOneWidget);
    expect(find.byTooltip('Lore options'), findsOneWidget);
    expect(find.text('Home mission'), findsOneWidget);
    expect(find.byTooltip('Mission options'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Story options'));
    await tester.tap(find.byTooltip('Story options'));
    await tester.pumpAndSettle();
    expect(find.text('Watch Later'), findsWidgets);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 2));
  });
}
