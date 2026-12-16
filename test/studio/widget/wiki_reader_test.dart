import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// Part C widget tests: the in-app wiki reader, the Download
/// menu (identical in the feed card and the wiki reader), the
/// offline render from a stored download, the Saved page and
/// the wiki tab's Saved section + custom wikis.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late StudioRepository studio;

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
  });

  tearDownAll(() => env.dispose());

  Widget wrap(Widget page) =>
      env.app(page, providers: [Provider<AppStorage>.value(value: storage)]);

  /// Waits until [isSettled] is true (a feed-mark read is a
  /// Drift read, so a test waiting on one must pump until the
  /// finder shows it).
  Future<void> pumpUntil(
    WidgetTester tester,
    FutureOr<bool> Function() isSettled,
  ) async {
    await tester.runAsync(() async {
      for (int i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (await isSettled()) break;
      }
    });
    await tester.pump();
  }

  /// Pumps a few frames without settling: pages with a
  /// CachedNetworkImage (the reader's header, an image block)
  /// never settle in tests — the image load hangs on the real
  /// network — so `pumpAndSettle` times out there.
  Future<void> pumpPage(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
  }

  Future<void> resetMarks() async {
    for (final FeedMark mark in await studio.listSavedFeedMarks()) {
      await studio.clearFeedMark(mark.key);
    }
    for (final FeedMark mark in await studio.listFavoriteFeedMarks()) {
      await studio.clearFeedMark(mark.key);
    }
    for (final CustomWiki wiki in await studio.allCustomWikis()) {
      await studio.deleteCustomWiki(wiki.id);
    }
  }

  const WikiArticle wolfArticle = WikiArticle(
    title: 'Wolf',
    wikiName: 'WikiFur (English)',
    articleUrl: 'https://en.wikifur.com/wiki/Wolf',
    blocks: [
      JournalBlock(
        type: JournalBlockType.heading,
        data: {'text': 'Description', 'level': 2},
      ),
      JournalBlock(
        type: JournalBlockType.text,
        data: {'text': 'The wolf is a wild canine.'},
      ),
      JournalBlock(
        type: JournalBlockType.image,
        data: {'kind': 'url', 'value': 'https://example.com/wolf.jpg'},
      ),
    ],
  );

  Future<void> seedSavedWiki() async {
    await studio.setFeedMarkFields(
      'https://en.wikifur.com/wiki/Wolf',
      saved: true,
      content: journalBlocksToJson(wolfArticle.blocks),
      title: 'Wolf',
      feedTitle: 'WikiFur (English)',
    );
  }

  /// A scripted MediaWiki client: search answers from
  /// `wikifur-search.json`, parse from `wikifur-parse.json`.
  WikiClient scriptedWikiClient() {
    Map<String, dynamic> loadJson(String name) =>
        jsonDecode(
              File('test/studio/data/fixtures/feeds/$name').readAsStringSync(),
            )
            as Map<String, dynamic>;
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final String action =
              options.queryParameters['action'] as String? ?? '';
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: action == 'parse'
                  ? loadJson('wikifur-parse.json')
                  : loadJson('wikifur-search.json'),
            ),
          );
        },
      ),
    );
    return WikiClient(dio: dio);
  }

  group('WikiReaderPage', () {
    testWidgets('renders the article blocks and the wiki name', (tester) async {
      await tester.pumpWidget(wrap(const WikiReaderPage(article: wolfArticle)));
      await pumpPage(tester);

      expect(find.text('Wolf'), findsOneWidget);
      expect(find.text('WikiFur (English)'), findsOneWidget);
      expect(find.text('Description'), findsOneWidget);
      expect(find.text('The wolf is a wild canine.'), findsOneWidget);
    });

    testWidgets('the reader menu has Download', (tester) async {
      await resetMarks();
      await tester.pumpWidget(wrap(const WikiReaderPage(article: wolfArticle)));
      await pumpPage(tester);

      await tester.tap(find.byTooltip('Save options'));
      await pumpPage(tester);
      expect(find.text('Download'), findsOneWidget);
      expect(find.text('Watch Later'), findsOneWidget);
      expect(find.text('Mark as read'), findsOneWidget);
      expect(find.text('Edit tags and notes'), findsOneWidget);
      expect(find.text('Mark NSFW'), findsOneWidget);
    });

    testWidgets('Download in the reader stores the blocks JSON', (
      tester,
    ) async {
      await resetMarks();
      await tester.pumpWidget(wrap(const WikiReaderPage(article: wolfArticle)));
      await pumpPage(tester);

      await tester.tap(find.byTooltip('Save options'));
      await pumpPage(tester);
      await tester.tap(find.text('Download'));
      await pumpUntil(
        tester,
        () async =>
            (await studio.getFeedMark(wolfArticle.articleUrl))?.saved == true,
      );

      final FeedMark? mark = await studio.getFeedMark(wolfArticle.articleUrl);
      expect(mark, isNotNull);
      expect(mark!.saved, isTrue);
      expect(mark.title, 'Wolf');
      expect(mark.feedTitle, 'WikiFur (English)');
      expect(
        wikiArticleFromStoredContent(
          mark.content,
          fallbackTitle: 'Wolf',
          fallbackWikiName: 'WikiFur (English)',
          fallbackArticleUrl: wolfArticle.articleUrl,
        )?.blocks,
        wolfArticle.blocks,
      );
    });

    testWidgets('a failed load renders the downloaded copy offline', (
      tester,
    ) async {
      await resetMarks();
      await seedSavedWiki();
      await tester.pumpWidget(
        wrap(
          WikiReaderPage.load(
            title: 'Wolf',
            wikiName: 'WikiFur (English)',
            articleUrl: 'https://en.wikifur.com/wiki/Wolf',
            loader: () async => throw Exception('offline'),
          ),
        ),
      );
      await pumpUntil(
        tester,
        () => find.text('The wolf is a wild canine.').evaluate().isNotEmpty,
      );

      expect(find.text('Offline copy'), findsOneWidget);
      expect(find.text('The wolf is a wild canine.'), findsOneWidget);
      expect(find.text('Description'), findsOneWidget);
    });

    testWidgets('a failed load with no download shows the error', (
      tester,
    ) async {
      await resetMarks();
      await tester.pumpWidget(
        wrap(
          WikiReaderPage.load(
            title: 'Wolf',
            wikiName: 'WikiFur (English)',
            articleUrl: 'https://en.wikifur.com/wiki/Wolf',
            loader: () async => throw Exception('offline'),
          ),
        ),
      );
      await pumpUntil(
        tester,
        () => find.textContaining('No wiki page').evaluate().isNotEmpty,
      );

      expect(find.textContaining('No wiki page'), findsOneWidget);
      expect(find.text('Offline copy'), findsNothing);
    });
  });

  group('FeedItemActions Download', () {
    const FeedItem feedItem = FeedItem(
      title: 'Article',
      link: 'https://example.com/article',
      content: '<p>Downloaded body.</p>',
      feedTitle: 'News feed',
      feedUrl: 'https://example.com/feed',
    );

    testWidgets('the feed card menu has Download too', (tester) async {
      await resetMarks();
      await tester.pumpWidget(
        wrap(const Scaffold(body: FeedItemCard(item: feedItem))),
      );
      await pumpPage(tester);

      await tester.tap(find.byTooltip('Save options'));
      await pumpPage(tester);
      expect(find.text('Download'), findsOneWidget);
      expect(find.text('Watch Later'), findsOneWidget);
      expect(find.text('Mark as read'), findsOneWidget);
      expect(find.text('Edit tags and notes'), findsOneWidget);
    });

    testWidgets('Download stores the feed item body', (tester) async {
      await resetMarks();
      await tester.pumpWidget(
        wrap(const Scaffold(body: FeedItemCard(item: feedItem))),
      );
      await pumpPage(tester);

      await tester.tap(find.byTooltip('Save options'));
      await pumpPage(tester);
      await tester.tap(find.text('Download'));
      await pumpUntil(
        tester,
        () async => (await studio.getFeedMark(feedItem.link))?.saved == true,
      );

      final FeedMark? mark = await studio.getFeedMark(feedItem.link);
      expect(mark, isNotNull);
      expect(mark!.saved, isTrue);
      expect(mark.content, '<p>Downloaded body.</p>');
    });
  });

  group('FeedSavedPage', () {
    testWidgets('lists saved feed items and saved wiki articles', (
      tester,
    ) async {
      await resetMarks();
      await seedSavedWiki();
      await studio.setFeedMarkFields(
        'https://example.com/article',
        saved: true,
        content: '<p>Body.</p>',
        title: 'Article',
        feedTitle: 'News feed',
      );

      await tester.pumpWidget(wrap(const FeedSavedPage()));
      await pumpUntil(tester, () => find.text('Wolf').evaluate().isNotEmpty);

      expect(find.text('Wolf'), findsOneWidget);
      expect(find.text('Article'), findsOneWidget);
      expect(find.text('Nothing downloaded yet'), findsNothing);
    });

    testWidgets('a saved wiki card opens the reader from stored blocks', (
      tester,
    ) async {
      await resetMarks();
      await seedSavedWiki();

      await tester.pumpWidget(wrap(const FeedSavedPage()));
      await pumpUntil(tester, () => find.text('Wolf').evaluate().isNotEmpty);
      await tester.tap(find.text('Wolf'));
      await pumpPage(tester);

      expect(find.text('The wolf is a wild canine.'), findsWidgets);
      expect(find.text('Offline copy'), findsNothing);
    });

    testWidgets('empty without downloads', (tester) async {
      await resetMarks();
      await tester.pumpWidget(wrap(const FeedSavedPage()));
      await pumpUntil(
        tester,
        () => find.text('Nothing downloaded yet').evaluate().isNotEmpty,
      );

      expect(find.text('Nothing downloaded yet'), findsOneWidget);
    });
  });

  group('FeedsPage Saved chip', () {
    testWidgets('the Saved chip shows downloaded items as cards', (
      tester,
    ) async {
      await resetMarks();
      await seedSavedWiki();
      await FeedRepository(database: env.sqlite).insert(
        FeedSubscription(
          url: 'https://example.com/dead-feed',
          title: 'Dead feed',
        ),
      );
      final Dio dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            handler.reject(
              DioException(
                requestOptions: options,
                type: DioExceptionType.connectionError,
              ),
            );
          },
        ),
      );
      await tester.pumpWidget(wrap(FeedsPage(client: FeedClient(dio: dio))));
      await pumpUntil(
        tester,
        () => find.textContaining('Could not load').evaluate().isNotEmpty,
      );

      final Finder savedChip = find.byWidgetPredicate(
        (widget) =>
            widget is ChoiceChip && (widget.label as Text).data == 'Saved',
      );
      expect(savedChip, findsOneWidget);
      await tester.tap(savedChip);
      await pumpUntil(tester, () => find.text('Wolf').evaluate().isNotEmpty);
      expect(find.text('Wolf'), findsOneWidget);
      expect(find.textContaining('Could not load'), findsNothing);

      // Back to All: the saved card leaves, the feed error returns.
      await tester.tap(find.text('All'));
      await pumpUntil(
        tester,
        () => find.textContaining('Could not load').evaluate().isNotEmpty,
      );
      expect(find.text('Wolf'), findsNothing);
    });
  });

  group('FeedsSearchPage wiki tab', () {
    testWidgets('the Saved section lists downloaded wikis', (tester) async {
      await resetMarks();
      await seedSavedWiki();
      await studio.setFeedMarkFields(
        'https://example.com/article',
        saved: true,
        content: '<p>Body.</p>',
        title: 'Article',
        feedTitle: 'News feed',
      );

      await tester.pumpWidget(
        wrap(
          FeedsSearchPage(
            wikiClient: scriptedWikiClient(),
            initialTab: FeedsSearchTab.wikis,
          ),
        ),
      );
      await pumpUntil(tester, () => find.text('Saved').evaluate().isNotEmpty);

      // The saved wiki article is listed; the saved feed item
      // is not (it is not a wiki article).
      expect(find.text('Wolf'), findsOneWidget);
      expect(find.text('Article'), findsNothing);
    });

    testWidgets('tapping a result opens the reader, not the browser', (
      tester,
    ) async {
      await resetMarks();
      await tester.pumpWidget(
        wrap(
          FeedsSearchPage(
            wikiClient: scriptedWikiClient(),
            initialTab: FeedsSearchTab.wikis,
          ),
        ),
      );
      await pumpPage(tester);

      await tester.enterText(find.byType(TextField).first, 'wolf');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await pumpUntil(
        tester,
        () => find.text('Caliber Wolf').evaluate().isNotEmpty,
      );

      await tester.ensureVisible(find.text('Caliber Wolf').first);
      await pumpPage(tester);
      await tester.tap(find.text('Caliber Wolf').first);
      await pumpUntil(
        tester,
        () => find.text('Description').evaluate().isNotEmpty,
      );

      // The reader shows the parsed article (title 'Wolf' from
      // the parse fixture) with its blocks.
      expect(find.text('Description'), findsOneWidget);
      expect(
        find.text('The wolf is a wild canine with a coat of fur.'),
        findsOneWidget,
      );
    });

    testWidgets('a custom wiki can be added and deleted', (tester) async {
      await resetMarks();
      await tester.pumpWidget(
        wrap(
          FeedsSearchPage(
            wikiClient: scriptedWikiClient(),
            initialTab: FeedsSearchTab.wikis,
          ),
        ),
      );
      await pumpPage(tester);

      expect(find.text('My Wiki'), findsNothing);
      // §162: the picker is a source-style button showing the
      // selected wiki's icon (All wikis = select_all), not a
      // generic 'Wikis' button.
      expect(find.byIcon(Icons.select_all), findsOneWidget);
      expect(find.byTooltip('All wikis'), findsOneWidget);
      // §152: wikis live in the sources-style mini menu beside
      // the search bar, not a chip bar.
      await tester.tap(find.byTooltip('All wikis'));
      await pumpPage(tester);
      expect(find.text('All wikis'), findsWidgets);
      // §162: picking a wiki puts its icon/name on the button.
      await tester.tap(find.text('WikiFur (English)'));
      await pumpPage(tester);
      expect(find.byTooltip('WikiFur (English)'), findsOneWidget);
      expect(find.byIcon(Icons.select_all), findsNothing);
      await tester.tap(find.byTooltip('WikiFur (English)'));
      await pumpPage(tester);
      await tester.tap(find.text('All wikis').last);
      await pumpPage(tester);
      expect(find.byTooltip('All wikis'), findsOneWidget);
      await tester.tap(find.byTooltip('All wikis'));
      await pumpPage(tester);
      await tester.scrollUntilVisible(
        find.text('Manage wikis'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Manage wikis'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Add wiki'),
        -200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('Add wiki'));
      await pumpPage(tester);

      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField && widget.decoration?.labelText == 'Name',
        ),
        'My Wiki',
      );
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField && widget.decoration?.labelText == 'API URL',
        ),
        'https://example.com/w/api.php',
      );
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == 'Article URL',
        ),
        'https://example.com/wiki/',
      );
      await tester.tap(find.text('Add wiki').last);
      await pumpUntil(tester, () => find.text('My Wiki').evaluate().length > 1);

      expect(find.text('My Wiki'), findsWidgets);
      await tester.tap(find.text('Done'));
      await pumpPage(tester);
      // No chip bar: the added wiki shows in the mini menu.
      expect(find.text('My Wiki'), findsNothing);
      await tester.tap(find.byTooltip('All wikis'));
      await pumpPage(tester);
      await tester.scrollUntilVisible(
        find.text('My Wiki'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('My Wiki'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Manage wikis'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('Manage wikis'));
      await pumpPage(tester);
      await tester.tap(find.byIcon(Icons.delete));
      await pumpPage(tester);
      await tester.tap(find.text('Done'));
      await pumpPage(tester);
      await tester.tap(find.byTooltip('All wikis'));
      await pumpPage(tester);
      expect(find.text('My Wiki'), findsNothing);
    });
  });

  group('Wiki follow-up', () {
    Post post(int id) => Post(
      id: id,
      file: 'https://static1.e621.net/data/$id.png',
      sample: 'https://static1.e621.net/data/sample/$id.jpg',
      preview: 'https://static1.e621.net/data/preview/$id.jpg',
      width: 1000,
      height: 800,
      ext: 'png',
      size: 123,
      variants: null,
      tags: const {
        'general': ['intersex'],
      },
      uploaderId: 1,
      uploaderName: 'artist',
      createdAt: DateTime.utc(2026),
      updatedAt: null,
      score: 1,
      vote: null,
      isDeleted: false,
      rating: Rating.e,
      favCount: 1,
      isFavorited: false,
      commentCount: 0,
      description: '',
      sources: const [],
      pools: const [],
      relationships: const Relationships(
        parentId: null,
        hasChildren: false,
        hasActiveChildren: false,
        children: [],
      ),
    );

    const WikiArticle intersex = WikiArticle(
      title: 'intersex',
      wikiName: 'e621 Wiki',
      articleUrl: 'https://e621.net/wiki_pages/intersex',
      blocks: [
        JournalBlock(
          type: JournalBlockType.text,
          data: {'text': 'This tag is appropriate for a character.'},
        ),
      ],
      sourceKind: 'e621',
      tag: 'intersex',
      sourceHost: 'e621.net',
      examplePostIds: [1196306, 1991977],
    );

    testWidgets('reader shows example grid, recent and example header', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrap(
          WikiReaderPage(
            article: intersex,
            postSectionsLoader: (_) async => (
              examples: [post(1196306), post(1991977)],
              recent: [post(3000000)],
            ),
          ),
        ),
      );
      await pumpUntil(
        tester,
        () => find.text('Example posts').evaluate().isNotEmpty,
      );
      expect(find.text('Example posts'), findsOneWidget);
      expect(find.text('Recent posts'), findsOneWidget);
      expect(find.byType(PostImageTile), findsNWidgets(3));
    });

    testWidgets(
      '§595 shared wiki card: translucent box, no extra info, like and +',
      (tester) async {
        await resetMarks();
        await tester.pumpWidget(
          wrap(
            Scaffold(
              body: WikiArticleCard(
                title: 'intersex',
                wikiName: 'e621 Wiki',
                url: intersex.articleUrl,
                summary:
                    'thumb #1196306 This tag is appropriate for a character.',
                sourceKind: 'e621',
                sourceHost: 'e621.net',
                tag: 'intersex',
                examplePostIds: intersex.examplePostIds,
                coverLoader: () async =>
                    'https://static1.e621.net/data/sample/1196306.jpg',
                onTap: () {},
              ),
            ),
          ),
        );
        await pumpUntil(
          tester,
          () => find.byTooltip('Add to favorites').evaluate().isNotEmpty,
        );
        expect(find.textContaining('thumb #'), findsNothing);
        // §595: no excerpt/extra info below the translucent box.
        expect(
          find.text('This tag is appropriate for a character.'),
          findsNothing,
        );
        expect(find.byType(TranslucentCoverStrip), findsOneWidget);
        expect(find.byTooltip('Save options'), findsOneWidget);
        expect(find.byTooltip('Add to favorites'), findsOneWidget);
      },
    );

    testWidgets('§595 saved intersex keeps cover and actions, no excerpt', (
      tester,
    ) async {
      await resetMarks();
      final WikiArticle saved = intersex.copyWith(
        coverImageUrl: 'https://static1.e621.net/data/sample/1196306.jpg',
      );
      await studio.setFeedMarkFields(
        saved.articleUrl,
        saved: true,
        content: wikiArticleToStoredJson(saved),
        title: saved.title,
        feedTitle: saved.wikiName,
        imageUrl: saved.coverImageUrl,
      );
      await tester.pumpWidget(wrap(const FeedSavedPage()));
      await pumpUntil(
        tester,
        () => find.text('intersex').evaluate().isNotEmpty,
      );
      expect(
        find.text('This tag is appropriate for a character.'),
        findsNothing,
      );
      expect(find.byTooltip('Save options'), findsOneWidget);
      expect(find.byTooltip('Add to favorites'), findsOneWidget);
    });
  });
}
