import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// Round 25, agent F item 1 + 5: mainstream characters — the
/// Mainstream type chip filters the gallery (and the tile shows
/// the franchise), the editor saves franchise + source kind and
/// relationships, and the detail shows them contact-style (big
/// circular avatar, name, chips) with tappable per-source tags
/// that open the gallery search for that tag in that source.
///
/// No live reads: everything is inserted straight into the
/// in-memory database, and the tag tap only asserts the gallery
/// search page opens (its client load needs a real identity).
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late CharacterRepository repository;
  late int legoshiId;
  late int haruId;
  late int lunaId;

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
    legoshiId = await repository.insert(
      StudioCharacter(
        name: 'Legoshi',
        type: CharacterType.mainstream,
        species: 'Wolf',
        franchise: 'Beastars',
        sourceKind: 'anime',
        tags: const ['legoshi'],
        tagSource: 'derpibooru.org',
      ),
    );
    haruId = await repository.insert(
      StudioCharacter(
        name: 'Haru',
        type: CharacterType.mainstream,
        species: 'Rabbit',
        franchise: 'Beastars',
        sourceKind: 'anime',
      ),
    );
    lunaId = await repository.insert(
      StudioCharacter(name: 'Luna', species: 'Mare'),
    );
    await repository.insertRelationship(
      CharacterRelationship(characterId: legoshiId, relatedCharacterId: haruId),
    );
  });

  tearDownAll(() async {
    await env.dispose();
  });

  setUp(() async {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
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

  /// A tall surface so the whole editor form builds at once.
  void tallSurface(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
  }

  Finder fieldWithLabel(String label) => find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.labelText == label,
  );

  Future<void> pumpGallery(WidgetTester tester) async {
    await tester.pumpWidget(wrap(const CharactersPage()));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> pumpDetail(WidgetTester tester, int characterId) async {
    await tester.pumpWidget(
      wrap(CharacterDetailPage(characterId: characterId)),
    );
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('Mainstream chip filters the gallery and shows franchise', (
    tester,
  ) async {
    // A tall surface: the mosaic is lazy, and Legoshi sits on the
    // second row (newest first: Luna, Haru, Legoshi) — below the
    // fold of the 600px surface, so the grid never builds his tile
    // until scrolled to. Tall, every tile builds at once.
    tallSurface(tester);
    await pumpGallery(tester);
    expect(find.text('Legoshi'), findsOneWidget);
    expect(find.text('Luna'), findsOneWidget);
    // The chip row scrolls horizontally: the Mainstream chip sits
    // past the right edge, so bring it into view before tapping.
    final Finder mainstreamChip = find.widgetWithText(
      ChoiceChip,
      'Mainstream Character',
    );
    await tester.ensureVisible(mainstreamChip);
    await tester.pump();
    await tester.tap(mainstreamChip);
    await env.settle(tester, animating: true);
    expect(find.text('Legoshi'), findsOneWidget);
    expect(find.text('Haru'), findsOneWidget);
    expect(find.text('Luna'), findsNothing);
    // The tile shows the franchise under the name.
    expect(find.text('Mainstream Character • Beastars'), findsWidgets);
  });

  testWidgets('editor shows franchise fields only for mainstream', (
    tester,
  ) async {
    tallSurface(tester);
    final StudioCharacter? luna = await repository.get(lunaId);
    await tester.pumpWidget(wrap(CharacterEditorPage(character: luna)));
    await env.settle(tester, animating: true);
    expect(find.text('Franchise'), findsNothing);
    expect(find.text('Source kind'), findsNothing);
    await tester.tap(find.text('Mainstream Character'));
    await tester.pump();
    expect(find.text('Franchise'), findsOneWidget);
    expect(find.text('Source kind'), findsOneWidget);
    expect(find.text('anime'), findsOneWidget);
  });

  testWidgets('editor saves franchise and source kind', (tester) async {
    tallSurface(tester);
    final StudioCharacter? legoshi = await repository.get(legoshiId);
    await tester.pumpWidget(wrap(CharacterEditorPage(character: legoshi)));
    await env.settle(tester, animating: true);
    // Switch the source kind with a suggestion chip.
    await tester.tap(find.text('movie'));
    await tester.pump();
    await tester.tap(find.byTooltip('Save character'));
    await env.settle(tester, animating: true);
    await tester.runAsync(() async {
      final StudioCharacter? saved = await repository.get(legoshiId);
      expect(saved?.franchise, 'Beastars');
      expect(saved?.sourceKind, 'movie');
      expect(saved?.type, CharacterType.mainstream);
    });
  });

  testWidgets('new mainstream character with a relationship', (tester) async {
    tallSurface(tester);
    await tester.pumpWidget(wrap(const CharacterEditorPage()));
    await env.settle(tester, animating: true);
    await tester.enterText(fieldWithLabel('Name *'), 'Juno');
    await tester.tap(find.text('Mainstream Character'));
    await tester.pump();
    await tester.enterText(fieldWithLabel('Franchise'), 'Beastars');
    await tester.tap(find.text('anime'));
    await tester.pump();
    await tester.tap(find.text('Add relationship'));
    await env.settle(tester, animating: true);
    expect(find.text('Legoshi'), findsOneWidget);
    await tester.tap(find.text('Legoshi'));
    await env.settle(tester, animating: true);
    // The relation dialog defaults to 'friend'.
    expect(find.text('How are they related?'), findsOneWidget);
    await tester.tap(find.text('Add'));
    await env.settle(tester, animating: true);
    await tester.tap(find.byTooltip('Save character'));
    await env.settle(tester, animating: true);
    await tester.runAsync(() async {
      final List<StudioCharacter> all = await repository.all();
      final StudioCharacter juno = all.firstWhere(
        (character) => character.name == 'Juno',
      );
      expect(juno.type, CharacterType.mainstream);
      expect(juno.franchise, 'Beastars');
      expect(juno.sourceKind, 'anime');
      final List<(StudioCharacter, String)> related = await repository
          .relatedCharacters(juno.id!);
      expect(related.length, 1);
      expect(related.single.$1.name, 'Legoshi');
      expect(related.single.$2, 'friend');
    });
  });

  testWidgets('detail shows franchise and relationships, tap opens them', (
    tester,
  ) async {
    await pumpDetail(tester, legoshiId);
    expect(find.text('Beastars'), findsWidgets);
    expect(find.text('Relationships'), findsOneWidget);
    expect(find.text('Haru'), findsOneWidget);
    expect(find.text('friend'), findsOneWidget);
    await tester.tap(find.text('Haru'));
    await env.settle(tester, animating: true);
    // The related character's detail opened (the old page is
    // offstage, so its texts no longer match).
    expect(find.text('Legoshi'), findsNothing);
  });

  testWidgets('tag tap opens the gallery search for that source', (
    tester,
  ) async {
    await pumpDetail(tester, legoshiId);
    expect(find.text('legoshi'), findsOneWidget);
    await tester.tap(find.text('legoshi'));
    await env.settle(tester, animating: true);
    expect(find.byType(ArtistGalleryPage), findsOneWidget);
  });
}
