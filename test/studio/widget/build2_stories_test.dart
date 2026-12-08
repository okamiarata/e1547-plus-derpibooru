import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// Build 2, stories: the story card shows the cover, the tags
/// and the modification date; the story dialog offers a cover
/// image, tags and a feed category (and keeps the creation date
/// on edit); the chapter editor offers a cover image.
///
/// No live reads: everything is inserted straight into the
/// in-memory database. The cover image is a plain URL — its
/// CachedNetworkImage placeholder renders in tests (see
/// test/_support/images.dart).
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late CharacterRepository repository;

  late int coveredId;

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
    // The plain story goes in first, so the covered story is
    // the newest tile and sits on top of the list (no scrolling
    // needed to tap it).
    await repository.insertStory(CharacterStory(title: 'Plain Story'));
    coveredId = await repository.insertStory(
      CharacterStory(
        title: 'Covered Story',
        synopsis: 'A story with everything on it.',
        tags: ['sun', 'moon'],
        category: FeedCategory.music,
        cover: NoteImage.url('https://example.com/cover.png'),
      ),
    );
    await repository.insertChapter(
      CharacterChapter(storyId: coveredId, title: 'First', body: 'Begin.'),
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

  Future<void> pumpPage(WidgetTester tester) async {
    await tester.pumpWidget(wrap(const StoriesPage()));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('story card shows the cover, tags and date', (tester) async {
    await pumpPage(tester);
    // The covered story is the newest tile: its cover renders
    // above the title, its tags as chips, and its updated date
    // at the bottom of the card.
    expect(find.byType(CoverImage), findsOneWidget);
    expect(find.textContaining('Today'), findsWidgets);
    // The plain story sits below the fold: scroll it into view
    // and its card carries the same date line.
    await tester.drag(find.byType(GridView), const Offset(0, -400));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Plain Story'), findsOneWidget);
    expect(find.textContaining('Today'), findsNWidgets(2));
  });

  testWidgets('story detail shows the cover header and tags', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.text('Covered Story'));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(CoverImage), findsOneWidget);
    expect(find.text('sun'), findsOneWidget);
    // The date line reads "Updated <date>".
    final CharacterStory story = (await repository.getStory(coveredId))!;
    expect(
      find.text('Updated ${DateFormatting.named(story.updatedAt)}'),
      findsOneWidget,
    );
    // The chapter row sits below the fold of the detail page
    // (tall cover + synopsis + tags): scroll it into view.
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('First'), findsOneWidget);
  });

  testWidgets('the story dialog offers cover, tags and category', (
    tester,
  ) async {
    await pumpPage(tester);
    await tester.tap(find.byType(FloatingActionButton));
    await env.settle(tester, animating: true);
    expect(find.text('Write a story'), findsOneWidget);
    expect(find.text('Import a fanfic'), findsOneWidget);
    await tester.tap(find.text('Write a story'));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Cover image'), findsOneWidget);
    expect(find.text('No cover image yet.'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Tags'), findsOneWidget);
    expect(
      find.widgetWithText(
        DropdownButtonFormField<FeedCategory>,
        'Feed category',
      ),
      findsOneWidget,
    );
  });

  testWidgets('saving a story in the dialog keeps tags and category', (
    tester,
  ) async {
    await pumpPage(tester);
    await tester.tap(find.byType(FloatingActionButton));
    await env.settle(tester, animating: true);
    expect(find.text('Write a story'), findsOneWidget);
    expect(find.text('Import a fanfic'), findsOneWidget);
    await tester.tap(find.text('Write a story'));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.enterText(
      find.widgetWithText(TextField, 'Title *'),
      'Dialog Story',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Tags'),
      'alpha beta',
    );
    // Pick the Music category from the dropdown (below the
    // fold of the dialog: drag the dialog's own scroll view
    // up first — not the list behind it).
    final Finder categoryField = find.widgetWithText(
      DropdownButtonFormField<FeedCategory>,
      'Feed category',
    );
    await tester.drag(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(SingleChildScrollView),
      ),
      const Offset(0, -300),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(categoryField);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Music').last);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Save'));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
    final List<CharacterStory> stories = await repository.allStories();
    final CharacterStory saved = stories.singleWhere(
      (story) => story.title == 'Dialog Story',
    );
    expect(saved.tags, ['alpha', 'beta']);
    expect(saved.category, FeedCategory.music);
    expect(saved.cover, isNull);
  });

  testWidgets('editing a story keeps its creation date', (tester) async {
    // Age the story in place, then edit only its title through
    // the dialog: createdAt must survive the edit.
    await repository.insertStory(CharacterStory(title: 'Aged Story'));
    final CharacterStory aged = (await repository.allStories()).singleWhere(
      (story) => story.title == 'Aged Story',
    );
    await env.sqlite.customStatement(
      'UPDATE character_stories_table SET created_at = '
      "'2020-01-02T03:04:05.000' WHERE id = ?",
      [aged.id],
    );
    await pumpPage(tester);
    await tester.tap(find.text('Aged Story'));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byIcon(Icons.edit));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.enterText(
      find.widgetWithText(TextField, 'Title *'),
      'Aged Story (edited)',
    );
    await tester.tap(find.text('Save'));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
    final CharacterStory edited = (await repository.allStories()).singleWhere(
      (story) => story.title == 'Aged Story (edited)',
    );
    expect(edited.createdAt, DateTime(2020, 1, 2, 3, 4, 5));
  });

  testWidgets('the chapter editor offers a cover image', (tester) async {
    // Open the detail page directly: by now the list holds
    // stories newer than the covered one, so its tile is not
    // even built until scrolled to.
    await tester.pumpWidget(wrap(StoryDetailPage(storyId: coveredId)));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
    // The chapter row sits below the fold (tall cover +
    // synopsis + tags): scroll it into view first.
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('First'));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
    // Chapter tap opens the reader; edit is explicit.
    await tester.tap(find.byTooltip('Edit chapter'));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Chapter 1: First'), findsOneWidget);
    expect(find.text('Cover image'), findsOneWidget);
    expect(find.text('No cover image yet.'), findsOneWidget);
    // Saving without picking keeps the chapter (cover null).
    await tester.tap(find.byIcon(Icons.check));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
    final List<CharacterChapter> chapters = await repository.chaptersForStory(
      coveredId,
    );
    expect(chapters.single.title, 'First');
    expect(chapters.single.cover, isNull);
  });
}
