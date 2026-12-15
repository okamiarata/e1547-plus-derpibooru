import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// The characters-mode Home, round 25: Recently updated is a
/// 2-column mosaic grid (never a list), the type chips include
/// Mainstream, and the new Media Characters, Stories
/// (Story / Fan Fic) and Lore / Wiki sections render in grid/card
/// form.
///
/// No live reads: everything is inserted straight into the
/// in-memory database.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late CharacterRepository characters;
  late StudioRepository studio;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    characters = CharacterRepository(database: env.sqlite);
    studio = StudioRepository(database: env.sqlite);

    await characters.insert(StudioCharacter(name: 'My OC', species: 'Wolf'));
    await characters.insert(
      StudioCharacter(
        name: 'Legoshi',
        type: CharacterType.mainstream,
        species: 'Wolf',
        franchise: 'Beastars',
        sourceKind: 'anime',
      ),
    );
    await characters.insert(
      StudioCharacter(
        name: 'Haru',
        type: CharacterType.mainstream,
        species: 'Rabbit',
        franchise: 'Beastars',
        sourceKind: 'anime',
      ),
    );
    await characters.insertStory(
      CharacterStory(
        title: 'Beastars fic',
        synopsis: 'A fan fic.',
        kind: CharacterStoryKind.fanfic,
      ),
    );
    await characters.insertStory(
      CharacterStory(title: 'Original tale', synopsis: 'A story.'),
    );
    await studio.insertLoreEntry(LoreEntry(title: 'Cherryton lore'));
  });

  tearDownAll(() async {
    await env.dispose();
  });

  setUp(() async {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  Future<void> pumpHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      env.app(
        const CharactersHomePage(),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester, animating: true);
  }

  testWidgets('recently updated is a grid, not a list', (tester) async {
    await pumpHome(tester);

    // The list tile is gone from the Home (Search still uses it).
    expect(find.byType(CharacterListTile), findsNothing);
    // Grids for Recently updated, Mainstream, Stories, Lore.
    expect(find.byType(GridView), findsNWidgets(4));
    // Mainstream characters appear in both grids.
    expect(find.text('Legoshi'), findsNWidgets(2));
    expect(find.text('Haru'), findsNWidgets(2));
    expect(find.text('My OC'), findsOneWidget);
  });

  testWidgets('§416 At a glance buttons replace type chips', (tester) async {
    await pumpHome(tester);

    // Character-type tag chips are gone; quantities are the
    // 8 selectable At a glance buttons.
    expect(find.text('Your characters'), findsNothing);
    expect(find.byType(Chip), findsNothing);
    expect(find.text('At a glance'), findsOneWidget);
    for (final String label in [
      'Characters',
      'Stories',
      'Comics',
      'Lore',
      'Missions',
      'Favourites',
      'Watch Later',
      'Readed',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    // 3 characters, 2 stories, 1 lore entry.
    expect(
      find.descendant(
        of: find.ancestor(
          of: find.text('Characters'),
          matching: find.byType(HomeCountCard),
        ),
        matching: find.text('3'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('mainstream, stories and lore sections show', (tester) async {
    await pumpHome(tester);

    expect(find.text('Media Characters'), findsOneWidget);
    expect(find.text('Stories / Fanfics'), findsOneWidget);
    expect(find.text('Beastars fic'), findsOneWidget);
    expect(find.textContaining('Fan Fic'), findsOneWidget);
    expect(find.text('Original tale'), findsOneWidget);
    expect(find.textContaining('Story'), findsWidgets);
    expect(find.text('Lore / Wiki'), findsOneWidget);
    expect(find.text('Cherryton lore'), findsOneWidget);
  });

  testWidgets('add button offers every Fiction section', (tester) async {
    await pumpHome(tester);
    await tester.tap(find.byTooltip('Add to Fiction'));
    await env.settle(tester, animating: true);
    // §412: the sheet's own labels (the Home behind it has
    // similarly named section headers).
    for (final String label in [
      'Character',
      'Story / Fanfic',
      'Comic',
      'Lore / Wiki',
      'Mission / Quest',
    ]) {
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(label),
        ),
        findsOneWidget,
        reason: label,
      );
    }
  });

  testWidgets('tapping a story opens its detail page', (tester) async {
    await pumpHome(tester);

    await tester.tap(find.text('Beastars fic'));
    await env.settle(tester, animating: true);
    expect(find.byTooltip('Edit story'), findsOneWidget);
    expect(find.text('Chapters'), findsOneWidget);
  });

  testWidgets('tapping a mainstream character opens its detail', (
    tester,
  ) async {
    await pumpHome(tester);

    // The first 'Legoshi' is the Recently updated grid tile.
    await tester.tap(find.text('Legoshi').first);
    await env.settle(tester, animating: true);
    // The detail page is the only place with an Edit character
    // button.
    expect(find.byTooltip('Edit character'), findsOneWidget);
    expect(find.text('Beastars'), findsWidgets);
  });
}
