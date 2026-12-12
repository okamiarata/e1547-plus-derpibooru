import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// Roleplay and NSFW are their own columns in the character
/// detail, never stacked into the main profile column
/// (Okami, 2026-12-08, F-List import evidence).
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late int characterId;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    final CharacterRepository repository = CharacterRepository(
      database: env.sqlite,
    );
    characterId = await repository.insert(
      StudioCharacter(
        name: 'Never',
        species: 'Goetia',
        description: 'Profile text.',
        isRoleplay: true,
        roleplayBlocks: [JournalBlock.text('RP preferences text.')],
        isNsfw: true,
        nsfwBlocks: [JournalBlock.text('Sexual details text.')],
        infoBlocks: [JournalBlock.text('Extra info text.')],
      ),
    );
  });

  tearDownAll(() async {
    await env.dispose();
  });

  testWidgets('Roleplay and NSFW live in separate columns', (tester) async {
    tester.view.physicalSize = const Size(800, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      env.app(
        CharacterDetailPage(characterId: characterId),
        providers: [
          Provider<AppStorage>.value(value: storage),
          ChangeNotifierProvider<RouterDrawerController>.value(
            value: RouterDrawerController(destinations: const []),
          ),
        ],
      ),
    );
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));

    // Profile column: no Roleplay/NSFW content stacked in.
    expect(find.text('Profile text.'), findsOneWidget);
    expect(find.text('RP preferences text.'), findsNothing);
    expect(find.text('Sexual details text.'), findsNothing);

    await tester.tap(find.text('Roleplay'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('RP preferences text.'), findsOneWidget);
    expect(find.text('Profile text.'), findsNothing);
    expect(find.text('Sexual details text.'), findsNothing);

    await tester.tap(find.text('NSFW'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Sexual details text.'), findsOneWidget);
    expect(find.text('RP preferences text.'), findsNothing);
  });

  // Okami 2026-12-12 §130: NSFW off hides the NSFW column
  // button entirely; Profile/Roleplay stay.
  testWidgets('NSFW off hides the NSFW column button', (tester) async {
    tester.view.physicalSize = const Size(800, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(() => env.settings.hideNsfwPublished.value = false);
    await tester.pumpWidget(
      env.app(
        CharacterDetailPage(characterId: characterId),
        providers: [
          Provider<AppStorage>.value(value: storage),
          ChangeNotifierProvider<RouterDrawerController>.value(
            value: RouterDrawerController(destinations: const []),
          ),
        ],
      ),
    );
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('NSFW'), findsOneWidget);

    env.settings.hideNsfwPublished.value = true;
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('NSFW'), findsNothing);
    expect(find.text('Profile'), findsOneWidget);
    expect(find.text('Roleplay'), findsOneWidget);
    expect(find.text('Profile text.'), findsOneWidget);

    env.settings.hideNsfwPublished.value = false;
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('NSFW'), findsOneWidget);
  });
}
