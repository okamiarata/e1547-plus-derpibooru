import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// §225/§226: Creator and Fiction Timeline rows say what was
/// done and in what («Updated Journal: …»), show the cited
/// element's hover/cover and open the exact element on tap.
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
    final StudioRepository repository = StudioRepository(database: env.sqlite);
    await repository.insertNote(
      StudioNote(
        title: 'My journal entry',
        type: StudioNoteType.journal,
        blocks: [JournalBlock.text('Dear diary')],
        images: [NoteImage.url('https://example.com/hover.png')],
        heroImage: 'https://example.com/hover.png',
      ),
    );
    await CharacterRepository(database: env.sqlite).insertStory(
      CharacterStory(
        title: 'The Long Road',
        cover: NoteImage.url('https://example.com/story.png'),
      ),
    );
  });

  tearDownAll(() => env.dispose());

  Widget tile(StudioActivity entry) => env.app(
    Scaffold(body: StudioActivityTile(entry: entry)),
    providers: [Provider<AppStorage>.value(value: storage)],
  );

  displayTest('§225 journal row names the journal and opens it', (
    tester,
  ) async {
    await tester.pumpWidget(
      tile(
        StudioActivity(
          action: 'updated',
          section: 'note',
          target: 'My journal entry',
          createdAt: DateTime.now(),
        ),
      ),
    );
    await env.settle(tester, animating: true);
    expect(find.text('Updated Journal: My journal entry'), findsOneWidget);
    // Hover/cover of the cited journal, not just the section icon.
    expect(find.byType(CoverImage), findsWidgets);
    await tester.tap(find.byType(StudioActivityTile));
    await env.settle(tester, animating: true);
    expect(find.byType(JournalDetailPage), findsOneWidget);
  });

  displayTest('§226 story row names the story, hover and opens it', (
    tester,
  ) async {
    await tester.pumpWidget(
      tile(
        StudioActivity(
          action: 'updated',
          section: 'story',
          target: 'The Long Road',
          createdAt: DateTime.now(),
        ),
      ),
    );
    await env.settle(tester, animating: true);
    expect(find.text('Updated Story / Fanfic: The Long Road'), findsOneWidget);
    expect(find.byType(CoverImage), findsWidgets);
    await tester.tap(find.byType(StudioActivityTile));
    await env.settle(tester, animating: true);
    expect(find.byType(StoryDetailPage), findsOneWidget);
  });

  displayTest('deleted element still names its section, no cover', (
    tester,
  ) async {
    await tester.pumpWidget(
      tile(
        StudioActivity(
          action: 'deleted',
          section: 'character',
          target: 'Gone Wolf',
          createdAt: DateTime.now(),
        ),
      ),
    );
    await env.settle(tester, animating: true);
    expect(find.text('Deleted Character: Gone Wolf'), findsOneWidget);
    expect(find.byType(CoverImage), findsNothing);
  });
}
