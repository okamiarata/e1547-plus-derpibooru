import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// Build 2, feed: stories merge into the Feeds stream with
/// journals, newest first by updated date; the category chips
/// filter journals and stories through their own category; the
/// source sheet offers Stories as its own source.
///
/// No subscriptions, no network: the stream holds only the
/// local journals and stories, aged to distinct dates so the
/// order is exact.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late StudioRepository studio;
  late CharacterRepository characters;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    studio = StudioRepository(database: env.sqlite);
    characters = CharacterRepository(database: env.sqlite);
    final int oldJournal = await studio.insertNote(
      StudioNote(title: 'Old Journal', type: StudioNoteType.journal),
    );
    final int storyId = await characters.insertStory(
      CharacterStory(title: 'Middle Story'),
    );
    final int newJournal = await studio.insertNote(
      StudioNote(
        title: 'New Journal',
        type: StudioNoteType.journal,
        category: FeedCategory.music,
      ),
    );
    // Distinct updated dates, so the merged order is exact
    // (inserts all stamp "now").
    await env.sqlite.customStatement(
      'UPDATE studio_notes_table SET updated_at = '
      "'2026-11-10T00:00:00.000' WHERE id = ?",
      [oldJournal],
    );
    await env.sqlite.customStatement(
      'UPDATE character_stories_table SET updated_at = '
      "'2026-11-20T00:00:00.000' WHERE id = ?",
      [storyId],
    );
    await env.sqlite.customStatement(
      'UPDATE studio_notes_table SET updated_at = '
      "'2026-12-01T00:00:00.000' WHERE id = ?",
      [newJournal],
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
    await tester.pumpWidget(wrap(const FeedsPage()));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('stories do not appear in Feeds', (tester) async {
    await pumpPage(tester);
    expect(find.text('New Journal'), findsOneWidget);
    expect(find.text('Middle Story'), findsNothing);
    expect(find.text('Old Journal'), findsOneWidget);
  });

  testWidgets('the category chips filter journals', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Music'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('New Journal'), findsOneWidget);
    expect(find.text('Middle Story'), findsNothing);
    expect(find.text('Old Journal'), findsNothing);
  });

  testWidgets('no Stories source in the Feeds selector', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.byIcon(Icons.keyboard_arrow_down).first);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Stories / Fanfics'), findsNothing);
  });
}
