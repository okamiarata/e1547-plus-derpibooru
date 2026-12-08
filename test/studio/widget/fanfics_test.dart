import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// Fanfics phase 1 widget flow: the Feeds search has a Fanfics
/// tab, importing by URL shows a preview first and then lands
/// on the story detail with its chapters, tapping a chapter
/// opens the reader (not the editor) with previous/next, and
/// the detail offers Update fanfic. The client is a fixture —
/// no network.
class _FakeFanficClient extends FanficClient {
  int chapters = 2;

  @override
  Future<FanficStory> fetchStory(String input) async {
    if (parseFimfictionStoryId(input) == null) {
      throw const FanficException('Paste a Fimfiction story URL or ID.');
    }
    return FanficStory(
      externalId: '289663',
      title: 'Summer Island',
      author: 'Bachiavellian',
      authorUrl: 'https://www.fimfiction.net/user/132930',
      sourceUrl: 'https://www.fimfiction.net/story/289663/summer-island',
      rating: 'Everyone',
      status: 'Complete',
      synopsis: 'Sweetie Belle does not believe in seaponies.',
      wordCount: 10825,
      chapters: [
        for (int i = 1; i <= chapters; i++)
          FanficChapterMeta(
            externalId: '${837076 + i}',
            title: 'Chapter $i',
            words: 1000 * i,
            link: 'https://www.fimfiction.net/story/289663/$i/x/y',
          ),
      ],
    );
  }
}

void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late _FakeFanficClient client;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    client = _FakeFanficClient();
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

  testWidgets('fanfics tab imports by URL with preview, reader opens', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        FeedsSearchPage(
          initialTab: FeedsSearchTab.fanfics,
          fanficClient: client,
        ),
      ),
    );
    await env.settle(tester, animating: true);
    expect(find.text('Fanfics'), findsWidgets);
    expect(find.text('No imported fanfics yet'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(
        TextField,
        'Fimfiction, DeviantArt or SoFurry story URL',
      ),
      'https://www.fimfiction.net/story/289663/summer-island',
    );
    await tester.tap(find.text('Fetch preview'));
    await env.settle(tester, animating: true);
    // Preview before apply: nothing imported yet.
    expect(find.text('Summer Island'), findsOneWidget);
    expect(find.text('by Bachiavellian'), findsOneWidget);
    expect(find.text('Import 2 chapters'), findsOneWidget);

    await tester.ensureVisible(find.text('Import 2 chapters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import 2 chapters'));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));

    // Lands on the story detail: author/rating/source chips,
    // update + open actions, chapter list.
    expect(find.text('Update fanfic'), findsOneWidget);
    expect(find.text('Open on Fimfiction'), findsOneWidget);
    expect(find.text('Chapter 1'), findsOneWidget);
    expect(find.text('Chapter 2'), findsOneWidget);

    // Tapping a chapter opens the reader, not the editor.
    await tester.ensureVisible(find.text('Chapter 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chapter 1'));
    await env.settle(tester, animating: true);
    expect(find.text('Chapter 1 of 2'), findsOneWidget);
    expect(find.textContaining('metadata only'), findsWidgets);
    expect(find.byTooltip('Edit chapter'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await env.settle(tester, animating: true);
    expect(find.text('Chapter 2 of 2'), findsOneWidget);

    await tester.tap(find.text('Previous'));
    await env.settle(tester, animating: true);
    expect(find.text('Chapter 1 of 2'), findsOneWidget);
  });

  testWidgets('update fanfic inserts only the new chapter', (tester) async {
    final CharacterRepository repository = CharacterRepository(
      database: env.sqlite,
    );
    final CharacterStory? story = await repository.findStoryByExternal(
      fimfictionSource,
      '289663',
    );
    expect(story, isNotNull);
    client.chapters = 3;
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () => updateFanficWithFeedback(
                context,
                repository,
                story!,
                client: client,
              ),
              child: const Text('Update'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Update'));
    await env.settle(tester, animating: true);
    expect(find.textContaining('1 new chapter'), findsOneWidget);
    final List<CharacterChapter> chapters = await repository.chaptersForStory(
      story!.id!,
    );
    expect(chapters.map((c) => c.title), [
      'Chapter 1',
      'Chapter 2',
      'Chapter 3',
    ]);
  });
}
