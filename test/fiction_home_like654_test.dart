import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '_support/environment.dart';
import '_support/harness.dart';

/// §654: Fiction Home story/lore tiles carry the same
/// shared like as their sections; Missions/Quests do not
/// use likes.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late int storyId;
  late int loreId;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    storyId = await CharacterRepository(
      database: env.sqlite,
    ).insertStory(CharacterStory(title: 'Liked home story'));
    loreId = await StudioRepository(database: env.sqlite).insertLoreEntry(
      LoreEntry(title: 'Liked home lore', blocks: [JournalBlock.text('x')]),
    );
    await StudioRepository(database: env.sqlite).insertTask(
      StudioTask(
        title: 'Home mission no like',
        scope: StudioTaskScope.missions,
      ),
    );
    // Lore already liked in its section.
    await StudioRepository(
      database: env.sqlite,
    ).setFeedMarkFields(loreMarkKey(loreId), favorite: true);
  });

  tearDownAll(() async => env.dispose());

  Widget app(Widget child) => env.app(
    child,
    providers: [
      Provider<AppStorage>.value(value: storage),
      ChangeNotifierProvider<RouterDrawerController>.value(
        value: RouterDrawerController(destinations: const []),
      ),
    ],
  );

  testWidgets('§654 Home story/lore like, mission none, favourites sync', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(const CharactersHomePage()));
    await env.settle(tester, animating: true);
    expect(find.text('Liked home story'), findsOneWidget);
    expect(find.text('Liked home lore'), findsOneWidget);
    expect(find.text('Home mission no like'), findsOneWidget);
    // Story outline + lore filled; no heart for mission.
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    expect(find.byIcon(Icons.favorite), findsWidgets);
    final Finder storyHeart = find.descendant(
      of: find.byWidgetPredicate(
        (w) => w is FictionLikeTile && w.markKey == storyMarkKey(storyId),
      ),
      matching: find.byIcon(Icons.favorite_border),
    );
    await tester.ensureVisible(storyHeart);
    await tester.tap(storyHeart);
    await env.settle(tester, animating: true);
    final FeedMark? mark = await StudioRepository(
      database: env.sqlite,
    ).getFeedMark(storyMarkKey(storyId));
    expect(mark?.favorite, isTrue);
    expect(find.byIcon(Icons.favorite_border), findsNothing);

    // Favourites lists both liked story and lore.
    await tester.pumpWidget(app(const StoriesPage(initialMark: 'favorites')));
    await env.settle(tester, animating: true);
    expect(find.text('Liked home story'), findsOneWidget);
    expect(find.text('Liked home lore'), findsOneWidget);
    expect(find.text('Home mission no like'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 2));
  });
}
