import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// The Characters gallery source filter: chips for All / F-List /
/// Wolfery / Local next to the type chips, composing with the
/// search and type filters. A character's source is where its
/// profile was synced from (`profileSource`); a hand-created
/// character — including one whose *tags* came from a publication
/// link — is Local.
///
/// No live reads: characters are inserted straight into the
/// in-memory database, images are never loaded, and the editor
/// preservation test saves without touching any sync.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late CharacterRepository repository;
  late int flistId;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    repository = CharacterRepository(database: env.sqlite);
    flistId = await repository.insert(
      StudioCharacter(
        name: 'Faye F-List',
        species: 'Fox',
        profileSource: 'f-list.net',
      ),
    );
    await repository.insert(
      StudioCharacter(
        name: 'Wally Wolfery',
        type: CharacterType.fursona,
        species: 'Wolf',
        profileSource: 'wolfery.com',
      ),
    );
    await repository.insert(
      StudioCharacter(name: 'Lena Local', species: 'Rabbit'),
    );
    await repository.insert(
      StudioCharacter(
        name: 'Tara Tags',
        type: CharacterType.ponysona,
        species: 'Pony',
        tags: const ['pony'],
        tagSource: 'derpibooru.org',
        tagLink: 'https://derpibooru.org/images/3942193',
      ),
    );
  });

  tearDownAll(() async {
    await env.dispose();
  });

  Widget wrap(Widget page) => env.app(
    page,
    providers: [
      Provider<AppStorage>.value(value: storage),
      ChangeNotifierProvider<RouterDrawerController>.value(
        value: RouterDrawerController(destinations: const []),
      ),
    ],
  );

  Future<void> pumpGallery(WidgetTester tester) async {
    await tester.pumpWidget(wrap(const CharactersPage()));
    await env.settle(tester, animating: true);
    // The list loads from the local database: give the
    // FutureBuilder one more frame after the load completes, so
    // the grid is on screen before the test asserts on it.
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('All shows every character', (tester) async {
    await pumpGallery(tester);
    // The grid builds lazily: only the first row fits on screen,
    // so scroll each name into view before asserting on it. The
    // scrollable is the grid itself — the chip rows scroll too.
    for (final String name in [
      'Faye F-List',
      'Wally Wolfery',
      'Lena Local',
      'Tara Tags',
    ]) {
      await tester.scrollUntilVisible(
        find.text(name),
        300,
        scrollable: find.descendant(
          of: find.byType(GridView),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.text(name), findsOneWidget);
    }
  });

  testWidgets('F-List shows only F-List characters', (tester) async {
    await pumpGallery(tester);
    await tester.tap(find.text('F-List'));
    await env.settle(tester, animating: true);
    expect(find.text('Faye F-List'), findsOneWidget);
    expect(find.text('Wally Wolfery'), findsNothing);
    expect(find.text('Lena Local'), findsNothing);
    expect(find.text('Tara Tags'), findsNothing);
  });

  testWidgets('Wolfery shows only Wolfery characters', (tester) async {
    await pumpGallery(tester);
    await tester.tap(find.text('Wolfery'));
    await env.settle(tester, animating: true);
    expect(find.text('Wally Wolfery'), findsOneWidget);
    expect(find.text('Faye F-List'), findsNothing);
    expect(find.text('Lena Local'), findsNothing);
    expect(find.text('Tara Tags'), findsNothing);
  });

  testWidgets(
    'Local shows hand-created characters, including tag-synced ones',
    (tester) async {
      await pumpGallery(tester);
      await tester.tap(find.text('Local'));
      await env.settle(tester, animating: true);
      expect(find.text('Lena Local'), findsOneWidget);
      // Tags from a publication link do not change the profile
      // origin: Tara stays Local.
      expect(find.text('Tara Tags'), findsOneWidget);
      expect(find.text('Faye F-List'), findsNothing);
      expect(find.text('Wally Wolfery'), findsNothing);
    },
  );

  testWidgets('the source filter composes with the type filter', (
    tester,
  ) async {
    await pumpGallery(tester);
    // Type labels are also tile subtitles now (mosaic cards show
    // name + type), so tap the chips, not the bare text.
    await tester.tap(find.widgetWithText(ChoiceChip, 'OC'));
    await tester.tap(find.text('F-List'));
    await env.settle(tester, animating: true);
    // Faye is the only OC from F-List.
    expect(find.text('Faye F-List'), findsOneWidget);
    expect(find.text('Wally Wolfery'), findsNothing);
    expect(find.text('Lena Local'), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Fursona'));
    await env.settle(tester, animating: true);
    // No fursona came from F-List.
    expect(find.text('Faye F-List'), findsNothing);
    expect(find.text('No characters match'), findsOneWidget);
  });

  testWidgets('re-saving an F-List character keeps its source', (tester) async {
    final StudioCharacter? character = await repository.get(flistId);
    expect(character, isNotNull);
    await tester.pumpWidget(wrap(CharacterEditorPage(character: character)));
    await env.settle(tester, animating: true);
    await tester.tap(find.byTooltip('Save character'));
    await env.settle(tester, animating: true);
    final StudioCharacter? saved = await repository.get(flistId);
    expect(saved, isNotNull);
    expect(saved!.profileSource, 'f-list.net');
    expect(saved.name, 'Faye F-List');
  });
}
