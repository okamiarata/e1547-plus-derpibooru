import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// Round 25, agent F item 4: stories — the "Add a story" create
/// dialog itself offers Story / Fan Fic, a fan fic's cast can
/// include mainstream characters (a plain story's cannot), and
/// chapters are written with the shared block engine (text
/// blocks save, and the plain body stays in sync).
///
/// No live reads: everything is inserted straight into the
/// in-memory database.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late CharacterRepository repository;
  late int legoshiId;
  late int fanficId;
  late int storyId;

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
        franchise: 'Beastars',
        sourceKind: 'anime',
      ),
    );
    await repository.insert(StudioCharacter(name: 'Luna', species: 'Mare'));
    fanficId = await repository.insertStory(
      CharacterStory(title: 'Beastars Nights', kind: CharacterStoryKind.fanfic),
    );
    storyId = await repository.insertStory(CharacterStory(title: 'A New Dawn'));
    await repository.insertChapter(
      CharacterChapter(
        storyId: storyId,
        title: 'Chapter One',
        body: 'It began.',
      ),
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

  Future<void> pumpStories(WidgetTester tester) async {
    await tester.pumpWidget(wrap(const StoriesPage()));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> pumpDetail(WidgetTester tester, int id) async {
    await tester.pumpWidget(wrap(StoryDetailPage(storyId: id)));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('create dialog offers Story or Fan Fic', (tester) async {
    // A taller viewport: the dialog now holds cover + tags +
    // category above the kind chooser, and on the default
    // surface the chooser sits below the fold. NOTE: this
    // harness runs at devicePixelRatio 3.0, so the physical
    // size must be scaled by it (physical 2400x4200 = logical
    // 800x1400); setting 800x1400 directly shrinks the tree
    // to 266x466 and the dialog overflows.
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800, 1400);
    addTearDown(tester.view.reset);
    await pumpStories(tester);
    await tester.tap(find.byType(FloatingActionButton));
    await env.settle(tester, animating: true);
    expect(find.text('Write a story'), findsOneWidget);
    expect(find.text('Import a fanfic'), findsOneWidget);
    await tester.tap(find.text('Write a story'));
    await env.settle(tester, animating: true);
    expect(find.text('Add a story'), findsOneWidget);
    // The kind chooser lives in the create dialog itself (the
    // finder is scoped to the dialog: the story tiles behind it
    // carry the same kind chips).
    final Finder inDialog = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('Story'),
    );
    expect(inDialog, findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Fan Fic'),
      ),
      findsOneWidget,
    );
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == 'Title *',
      ),
      'Moonlight Tales',
    );
    // Scoped to the dialog: the fan-fic story tile behind it
    // carries a 'Fan Fic' kind chip of its own, so an unscoped
    // tap is ambiguous.
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Fan Fic'),
      ),
    );
    await tester.pump();
    expect(
      find.text('A fan fic can cast mainstream characters too.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Save'));
    await env.settle(tester, animating: true);
    await tester.runAsync(() async {
      final List<CharacterStory> stories = await repository.allStories();
      final CharacterStory created = stories.firstWhere(
        (story) => story.title == 'Moonlight Tales',
      );
      expect(created.kind, CharacterStoryKind.fanfic);
    });
  });

  testWidgets('fan fic cast includes mainstream characters', (tester) async {
    await pumpDetail(tester, fanficId);
    expect(find.text('Fan Fic'), findsOneWidget);
    await tester.tap(find.text('Add to cast'));
    await env.settle(tester, animating: true);
    expect(find.text('Legoshi'), findsOneWidget);
    expect(find.text('Luna'), findsOneWidget);
    await tester.tap(find.text('Legoshi'));
    await env.settle(tester, animating: true);
    await tester.runAsync(() async {
      final List<StudioCharacter> cast = await repository.storyCast(fanficId);
      expect(cast.map((character) => character.id), contains(legoshiId));
    });
  });

  testWidgets('plain story cast excludes mainstream characters', (
    tester,
  ) async {
    await pumpDetail(tester, storyId);
    expect(find.text('Story'), findsOneWidget);
    await tester.tap(find.text('Add to cast'));
    await env.settle(tester, animating: true);
    expect(find.text('Luna'), findsOneWidget);
    expect(find.text('Legoshi'), findsNothing);
  });

  testWidgets('chapter editor uses blocks and keeps the body in sync', (
    tester,
  ) async {
    await pumpDetail(tester, storyId);
    await tester.tap(find.text('Chapter One'));
    await env.settle(tester, animating: true);
    // Reader first; the editor is the explicit action.
    expect(find.text('Chapter 1 of 1'), findsOneWidget);
    await tester.tap(find.byTooltip('Edit chapter'));
    await env.settle(tester, animating: true);
    expect(find.byType(BlockEditor), findsOneWidget);
    // The body-only chapter starts as one text block.
    Finder textBlockField() => find.byWidgetPredicate(
      (widget) => widget is TextField && widget.decoration?.labelText == 'Text',
    );
    expect(textBlockField(), findsOneWidget);
    expect(
      tester.widget<TextField>(textBlockField()).controller?.text,
      'It began.',
    );
    await tester.enterText(textBlockField(), 'It began again.');
    await tester.pump();
    await tester.tap(find.byTooltip('Save chapter'));
    await env.settle(tester, animating: true);
    await tester.runAsync(() async {
      final List<CharacterChapter> chapters = await repository.chaptersForStory(
        storyId,
      );
      final CharacterChapter chapter = chapters.single;
      expect(chapter.blocks.length, 1);
      expect(chapter.blocks.single.text, 'It began again.');
      expect(chapter.body, 'It began again.');
    });
  });

  testWidgets('new chapter starts empty in the block editor', (tester) async {
    await pumpDetail(tester, fanficId);
    await tester.tap(find.text('Add chapter'));
    await env.settle(tester, animating: true);
    expect(find.text('New chapter'), findsOneWidget);
    expect(find.byType(BlockEditor), findsOneWidget);
    expect(find.text('Add block'), findsOneWidget);
  });
}
