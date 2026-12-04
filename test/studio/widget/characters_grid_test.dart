import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// The Characters gallery as a mosaic, like the Custom Templates
/// one: each card shows the character's first image as the cover,
/// with the name and the type below; a character without an image
/// shows a placeholder tile, never a broken one. The Roleplay
/// Character type appears in the type chips and composes with
/// the source filter.
///
/// No live reads: characters are inserted straight into the
/// in-memory database, and the image view never loads (the test
/// cache manager serves no images).
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late CharacterRepository repository;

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
    await repository.insert(
      StudioCharacter(
        name: 'Ivy Image',
        type: CharacterType.fursona,
        species: 'Fox',
        images: const [
          CharacterImage(kind: 'url', path: 'https://example.com/art.png'),
        ],
      ),
    );
    await repository.insert(
      StudioCharacter(name: 'Nia NoImage', species: 'Rabbit'),
    );
    await repository.insert(
      StudioCharacter(
        name: 'Rin Roleplay',
        type: CharacterType.roleplay,
        roleplaySystem: 'D&D 5e',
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
    // FutureBuilder one more frame after the load completes.
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('grid shows the character image as the cover', (tester) async {
    await pumpGallery(tester);
    // Ivy may sit below the fold: scroll her tile into view.
    await tester.scrollUntilVisible(
      find.text('Ivy Image'),
      300,
      scrollable: find.descendant(
        of: find.byType(GridView),
        matching: find.byType(Scrollable),
      ),
    );
    final Finder ivyCard = find.ancestor(
      of: find.text('Ivy Image'),
      matching: find.byType(Card),
    );
    expect(
      find.descendant(of: ivyCard, matching: find.byType(CharacterImageView)),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(GridView),
        matching: find.text('Fursona'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('characters without an image show a placeholder tile', (
    tester,
  ) async {
    await pumpGallery(tester);
    // The placeholder is the paw icon inside the character's
    // own card — scoped per tile, so lazy building cannot miscount.
    for (final String name in ['Nia NoImage', 'Rin Roleplay']) {
      await tester.scrollUntilVisible(
        find.text(name),
        300,
        scrollable: find.descendant(
          of: find.byType(GridView),
          matching: find.byType(Scrollable),
        ),
      );
      final Finder card = find.ancestor(
        of: find.text(name),
        matching: find.byType(Card),
      );
      expect(
        find.descendant(of: card, matching: find.byIcon(Icons.pets)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.byType(CharacterImageView)),
        findsNothing,
      );
    }
  });

  testWidgets('Roleplay Character appears in the type chips and filters', (
    tester,
  ) async {
    await pumpGallery(tester);
    final Finder roleplayChip = find.widgetWithText(
      ChoiceChip,
      'Roleplay Character',
    );
    expect(roleplayChip, findsOneWidget);
    // The chip sits at the end of the scrolling chips row:
    // bring it into view before tapping it.
    await tester.ensureVisible(roleplayChip);
    await tester.tap(roleplayChip);
    await env.settle(tester, animating: true);
    expect(find.text('Rin Roleplay'), findsOneWidget);
    expect(find.text('Ivy Image'), findsNothing);
    expect(find.text('Nia NoImage'), findsNothing);
  });

  testWidgets('roleplay type composes with the source filter', (tester) async {
    await pumpGallery(tester);
    final Finder roleplayChip = find.widgetWithText(
      ChoiceChip,
      'Roleplay Character',
    );
    await tester.ensureVisible(roleplayChip);
    await tester.tap(roleplayChip);
    await env.settle(tester, animating: true);
    // Rin is Local: the Local source chip keeps her, F-List hides
    // her.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Local'));
    await env.settle(tester, animating: true);
    expect(find.text('Rin Roleplay'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'F-List'));
    await env.settle(tester, animating: true);
    expect(find.text('Rin Roleplay'), findsNothing);
    expect(find.text('No characters match'), findsOneWidget);
  });
}
