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
  Set<String>? lastSearchSources;
  int searchCalls = 0;

  @override
  Future<FanficSearchPage> search(
    String query, {
    Set<String> sources = const {
      fimfictionSource,
      deviantArtSource,
      soFurrySource,
    },
    int page = 1,
  }) async {
    searchCalls++;
    lastSearchSources = sources;
    return const FanficSearchPage(
      results: [
        FanficSearchResult(
          source: fimfictionSource,
          externalId: '289663',
          url: 'https://www.fimfiction.net/story/289663/summer-island',
          title: 'Summer Island',
          author: 'Bachiavellian',
        ),
      ],
      errors: {soFurrySource: 'SoFurry did not answer.'},
    );
  }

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
    await tester.drag(find.byType(ListView).first, const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.text('No imported fanfics yet'), findsOneWidget);
    await tester.drag(find.byType(ListView).first, const Offset(0, 400));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(
        TextField,
        'Fanfic story URL (Fimfiction, DeviantArt, SoFurry, FurAffinity, WildDream, Wattpad, FanFiction.net, Archive of Our Own, MLP Fictions, FSE)',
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

  testWidgets('search panel finds, previews and imports', (tester) async {
    int? importedId;
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: SingleChildScrollView(
            child: FanficSearchPanel(
              client: client,
              onImported: (storyId, result) => importedId = storyId,
            ),
          ),
        ),
      ),
    );
    await env.settle(tester, animating: true);
    await tester.enterText(
      find.widgetWithText(TextField, 'Search title, author or tag'),
      'Summer Island',
    );
    await tester.tap(find.text('Search'));
    await env.settle(tester, animating: true);
    expect(find.text('Summer Island'), findsWidgets);
    expect(find.textContaining('SoFurry did not answer'), findsOneWidget);
    await tester.tap(find.text('Summer Island').last);
    await env.settle(tester, animating: true);
    expect(find.textContaining('Import'), findsWidgets);
    await tester.ensureVisible(find.textContaining('Import').last);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Import').last);
    await env.settle(tester, animating: true);
    expect(importedId, isNotNull);
  });

  testWidgets('§294 source icon beside search, All included', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: SingleChildScrollView(
            child: FanficSearchPanel(
              client: client,
              onImported: (storyId, result) {},
            ),
          ),
        ),
      ),
    );
    await env.settle(tester, animating: true);
    // Icon-only All button beside the field; no segmented source
    // bar under it anymore.
    expect(find.byTooltip('All sources'), findsOneWidget);
    expect(find.byIcon(Icons.select_all), findsOneWidget);
    expect(find.text('Fimfiction'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.enterText(
      find.widgetWithText(TextField, 'Search title, author or tag'),
      'Summer Island',
    );
    await tester.tap(find.byTooltip('All sources'));
    await env.settle(tester, animating: true);
    expect(find.text('Fanfic sources'), findsOneWidget);
    expect(find.text('All sources'), findsOneWidget);
    expect(find.text('Search every fanfic source'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Archive of Our Own'),
      200,
      scrollable: find.descendant(
        of: find.byType(SourceMenuSheet),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('Archive of Our Own'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Fimfiction'),
      -200,
      scrollable: find.descendant(
        of: find.byType(SourceMenuSheet),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(find.text('Fimfiction'));
    await env.settle(tester, animating: true);
    // Selecting a source with a query typed searches only it.
    expect(find.byTooltip('Fimfiction'), findsOneWidget);
    expect(client.lastSearchSources, {fimfictionSource});
    expect(find.text('Summer Island'), findsWidgets);

    await tester.tap(find.byTooltip('Fimfiction'));
    await env.settle(tester, animating: true);
    await tester.tap(find.text('All sources'));
    await env.settle(tester, animating: true);
    expect(find.byTooltip('All sources'), findsOneWidget);
    expect(client.lastSearchSources, contains(fimfictionSource));
    expect(client.lastSearchSources, contains(ao3Source));
    expect(client.lastSearchSources!.length, greaterThan(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('characters sources sheet lists only its section', (
    tester,
  ) async {
    // Phone width: the F-List actions used to overflow their
    // tile and overlap the icon here (Okami, 2026-12-11).
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) => Scaffold(
            appBar: const DefaultAppBar(
              title: Text('Stories'),
              actions: [CharactersSourcesButton()],
            ),
            body: const SizedBox(),
          ),
        ),
      ),
    );
    await env.settle(tester, animating: true);
    await tester.tap(find.byTooltip('Characters sources'));
    await env.settle(tester, animating: true);
    expect(find.text('Characters sources'), findsOneWidget);
    expect(find.text('Fimfiction'), findsOneWidget);
    expect(find.text('DeviantArt'), findsOneWidget);
    expect(find.text('SoFurry'), findsOneWidget);
    expect(find.text('MLP Fictions'), findsOneWidget);
    expect(find.text('Furry Search Engine'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('F-List'), 200);
    expect(find.text('F-List'), findsOneWidget);
    expect(find.text('Wolfery'), findsNothing);
    expect(find.text('e621'), findsNothing);
    expect(find.text('Derpibooru'), findsNothing);
    // F-List actions sit in their own horizontally scrollable
    // row under the tile, not overflowing it.
    await tester.ensureVisible(find.text('Search'));
    await env.settle(tester, animating: true);
    expect(tester.takeException(), isNull);
    expect(
      find.ancestor(
        of: find.text('Search'),
        matching: find.byType(HorizontalWheelScrollView),
      ),
      findsOneWidget,
    );
    expect(
      tester.getRect(find.text('Search')).top,
      greaterThanOrEqualTo(tester.getRect(find.text('F-List')).bottom),
    );
    await tester.drag(
      find.byType(HorizontalWheelScrollView).last,
      const Offset(-600, 0),
    );
    await env.settle(tester, animating: true);
    expect(tester.takeException(), isNull);
    final Rect myCharacters = tester.getRect(find.text('My characters'));
    expect(myCharacters.left, greaterThanOrEqualTo(0));
    expect(myCharacters.right, lessThanOrEqualTo(360));
  });
}
