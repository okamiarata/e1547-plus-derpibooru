import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// Widget smoke tests for the feeds-mode pages: the empty states
/// (no subscriptions, no useful pages) render with their Add
/// buttons. Fetching, dialogs and the wiki tabs are covered by
/// the data-layer tests and still need a real device (see
/// FEEDS.md, "What Okami must test").
void main() {
  String loadXml(String name) =>
      File('test/studio/data/fixtures/feeds/$name').readAsStringSync();

  /// A Dio answering every request with [body], so the page
  /// under test never touches the network (same shape as the
  /// stub in feed_client_test.dart).
  Dio stubDio({String? body, int statusCode = 200}) {
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) => handler.resolve(
          Response<String>(
            requestOptions: options,
            data: body ?? '',
            statusCode: statusCode,
          ),
        ),
      ),
    );
    return dio;
  }

  late TestEnvironment env;
  late AppStorage storage;
  late FeedRepository repository;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    repository = FeedRepository(database: env.sqlite);
  });

  tearDownAll(() => env.dispose());

  Widget wrap(Widget page) =>
      env.app(page, providers: [Provider<AppStorage>.value(value: storage)]);

  /// A Dio answering each feed URL with its own body, so the
  /// page under test can tell two feeds apart (the plain stub
  /// answers every URL with the same fixture).
  FeedClient clientByUrl(Map<String, String> bodies) {
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) => handler.resolve(
          Response<String>(
            requestOptions: options,
            data: bodies[options.uri.toString()] ?? '',
            statusCode: 200,
          ),
        ),
      ),
    );
    return FeedClient(dio: dio);
  }

  /// Two dated items with original tags, for the card tests.
  const String taggedRss =
      ' <?xml version="1.0"?><rss version="2.0"><channel>'
      ' <title>Test feed</title>'
      ' <item><title>First item</title>'
      ' <link>https://example.com/first</link>'
      ' <description>A first summary.</description>'
      ' <category>furry</category><category>news</category>'
      ' <pubDate>Wed, 02 Dec 2026 03:27:49 +0000</pubDate></item>'
      ' <item><title>Second item</title>'
      ' <link>https://example.com/second</link>'
      ' <description>A second summary.</description>'
      ' <pubDate>Tue, 01 Dec 2026 03:27:49 +0000</pubDate></item>'
      ' </channel></rss>';

  late StudioRepository studio;

  setUp(() {
    studio = StudioRepository(database: env.sqlite);
    // The image cache persists across tests in one file — a
    // card header cached in an earlier test would hide a
    // missing image here.
    PaintingBinding.instance.imageCache.clear();
  });

  /// Waits until [isSettled] is true (or the rounds run out):
  /// `env.settle` only tracks HTTP `_inFlight`, not real file
  /// I/O — a feed-mark write is a Drift write, so a test
  /// waiting on one must pump until the finder (or the row)
  /// shows it.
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

  /// The subscriptions left behind by an earlier test, so each
  /// test below starts from an empty feed list (the sqlite
  /// database is shared by the whole file).
  Future<void> resetFeeds() async {
    for (final FeedSubscription feed in await repository.all()) {
      await repository.delete(feed.id!);
    }
    for (final FeedMark mark in await studio.listFavoriteFeedMarks()) {
      await studio.clearFeedMark(mark.key);
    }
    for (final FeedMark mark in await studio.listWatchLaterFeedMarks()) {
      await studio.clearFeedMark(mark.key);
    }
    for (final FeedMark mark in await studio.listReadFeedMarks()) {
      await studio.clearFeedMark(mark.key);
    }
  }

  /// Deletes every note/journal, so each journals test below
  /// starts from an empty Journal section (the sqlite database
  /// is shared by the whole file).
  Future<void> resetNotes() async {
    for (final StudioNote note in await studio.allNotes()) {
      await studio.deleteNote(note.id!);
    }
  }

  /// Inserts one journal entry. [updatedAt] pins its updated
  /// date straight in the database (insertNote stamps "now",
  /// so the merge-order test sets the date itself instead).
  Future<int> insertJournal(String title, {DateTime? updatedAt}) async {
    final int id = await studio.insertNote(
      StudioNote(title: title, type: StudioNoteType.journal),
    );
    if (updatedAt != null) {
      await env.sqlite.customStatement(
        'UPDATE studio_notes_table SET updated_at = ? WHERE id = ?',
        [updatedAt.toIso8601String(), id],
      );
    }
    return id;
  }

  /// A client answering every feed URL with the Flayrah fixture.
  FeedClient stubClient() =>
      FeedClient(dio: stubDio(body: loadXml('rss-flayrah.xml')));

  /// The reader seam the tests pass into FeedsPage: no platform
  /// WebView is created, the stub text proves the reader opened
  /// with the tapped item.
  Widget readerStub(BuildContext context, FeedItem item) =>
      Text('reader:${item.title}');

  testWidgets('FeedsPage shows the no-feeds empty state', (tester) async {
    await tester.pumpWidget(wrap(const FeedsPage()));
    await tester.pumpAndSettle();
    expect(find.text('No feeds yet'), findsOneWidget);
    expect(find.text('Add a feed'), findsOneWidget);
  });

  testWidgets('a slow feed does not hold the stream on the spinner', (
    tester,
  ) async {
    await resetFeeds();
    await repository.insert(
      FeedSubscription(
        url: 'https://example.com/fast.xml',
        category: FeedCategory.news,
      ),
    );
    await repository.insert(
      FeedSubscription(
        url: 'https://example.com/slow.xml',
        category: FeedCategory.news,
      ),
    );
    final Completer<void> slow = Completer<void>();
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          if (options.uri.toString().contains('slow')) await slow.future;
          handler.resolve(
            Response<String>(
              requestOptions: options,
              data: taggedRss,
              statusCode: 200,
            ),
          );
        },
      ),
    );
    await tester.pumpWidget(
      wrap(
        FeedsPage(
          client: FeedClient(dio: dio),
          readerContentBuilder: readerStub,
        ),
      ),
    );
    await pumpUntil(
      tester,
      () => find.text('First item').evaluate().isNotEmpty,
    );
    // Fast feed painted while the slow one is still pending.
    expect(find.text('First item'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    slow.complete();
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await resetFeeds();
    await tester.pumpAndSettle();
  });

  testWidgets('FeedsPage home variant hides the manage button', (tester) async {
    await tester.pumpWidget(wrap(const FeedsPage(manage: false)));
    await tester.pumpAndSettle();
    expect(find.text('No feeds yet'), findsOneWidget);
    expect(find.byTooltip('Manage feeds'), findsNothing);
    expect(find.byTooltip('Refresh feeds'), findsOneWidget);
  });

  testWidgets('the grid/list toggle is gone, items render as cards', (
    tester,
  ) async {
    await resetFeeds();
    await repository.insert(
      FeedSubscription(
        url: 'https://example.com/news.xml',
        category: FeedCategory.news,
      ),
    );

    await tester.pumpWidget(
      wrap(FeedsPage(client: stubClient(), readerContentBuilder: readerStub)),
    );
    await tester.pumpAndSettle();

    // No toggle, no grid, no list rows — one Card per item.
    expect(find.byTooltip('Show as grid'), findsNothing);
    expect(find.byTooltip('Show as list'), findsNothing);
    expect(find.byType(GridView), findsNothing);
    expect(find.byType(FeedItemCard), findsWidgets);
    // The full title shows — cards do not truncate it.
    expect(
      find.text(
        'New Anthrodam Constructs The First Furry Convention in New York City',
      ),
      findsOneWidget,
    );
  });

  testWidgets('card headers show the item image when the feed provides one', (
    tester,
  ) async {
    await resetFeeds();
    await repository.insert(
      FeedSubscription(
        url:
            'https://www.youtube.com/feeds/videos.xml?channel_id=UC_x5XG1OV2P6uZZ5FSM9Ttw',
        category: FeedCategory.videos,
      ),
    );
    final FeedClient client = FeedClient(
      dio: stubDio(body: loadXml('atom-youtube.xml')),
    );

    await tester.pumpWidget(
      wrap(FeedsPage(client: client, readerContentBuilder: readerStub)),
    );
    await tester.pumpAndSettle();

    expect(find.byType(GridView), findsNothing);
    expect(find.byType(FeedItemCard), findsWidgets);
    // The YouTube fixture carries media:thumbnail images.
    expect(find.byType(CachedNetworkImage), findsWidgets);
  });

  testWidgets('initialCategory pre-filters the page to that category', (
    tester,
  ) async {
    await resetFeeds();
    await repository.insert(
      FeedSubscription(
        url: 'https://example.com/news.xml',
        category: FeedCategory.news,
      ),
    );
    await repository.insert(
      FeedSubscription(
        url: 'https://example.com/music.xml',
        category: FeedCategory.music,
      ),
    );

    await tester.pumpWidget(
      wrap(
        FeedsPage(
          client: stubClient(),
          initialCategory: FeedCategory.news,
          readerContentBuilder: readerStub,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Two categories are present, so the chips show — and the
    // News one starts selected (the drawer category entries
    // open the page this way).
    final ChoiceChip newsChip = tester.widget<ChoiceChip>(
      find.byWidgetPredicate(
        (widget) =>
            widget is ChoiceChip && (widget.label as Text).data == 'News',
      ),
    );
    expect(newsChip.selected, isTrue);
    // The music group is hidden: each item title shows once,
    // not once per feed.
    expect(find.text('Grand Theft Fursuit Design'), findsOneWidget);
  });

  testWidgets('tapping an item opens the in-app reader', (tester) async {
    await resetFeeds();
    await repository.insert(
      FeedSubscription(
        url: 'https://example.com/news.xml',
        category: FeedCategory.news,
      ),
    );

    await tester.pumpWidget(
      wrap(FeedsPage(client: stubClient(), readerContentBuilder: readerStub)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Grand Theft Fursuit Design'));
    await tester.pumpAndSettle();

    expect(find.byType(FeedReaderPage), findsOneWidget);
    expect(find.text('reader:Grand Theft Fursuit Design'), findsOneWidget);
  });

  testWidgets('items from all feeds merge chronologically', (tester) async {
    await resetFeeds();
    await repository.insert(
      FeedSubscription(url: 'https://example.com/news.xml'),
    );
    await repository.insert(
      FeedSubscription(url: 'https://example.com/music.xml'),
    );
    final FeedClient client = clientByUrl({
      'https://example.com/news.xml':
          ' <?xml version="1.0"?><rss version="2.0"><channel>'
          ' <title>News feed</title>'
          ' <item><title>News item</title>'
          ' <link>https://example.com/news-item</link>'
          ' <pubDate>Wed, 02 Dec 2026 03:27:49 +0000</pubDate></item>'
          ' </channel></rss>',
      'https://example.com/music.xml':
          ' <?xml version="1.0"?><rss version="2.0"><channel>'
          ' <title>Music feed</title>'
          ' <item><title>Music item</title>'
          ' <link>https://example.com/music-item</link>'
          ' <pubDate>Tue, 01 Dec 2026 03:27:49 +0000</pubDate></item>'
          ' </channel></rss>',
    });

    await tester.pumpWidget(
      wrap(FeedsPage(client: client, readerContentBuilder: readerStub)),
    );
    await tester.pumpAndSettle();

    // One merged stream, newest first — no group headers.
    expect(find.byType(FeedItemCard), findsNWidgets(2));
    final double newsTop = tester.getTopLeft(find.text('News item')).dy;
    final double musicTop = tester.getTopLeft(find.text('Music item')).dy;
    expect(newsTop, lessThan(musicTop));
  });

  testWidgets('the source selector filters the stream to one feed', (
    tester,
  ) async {
    // Feeds mode: the viewer-mode identity switcher (which also
    // carries a chevron) stays out of the app bar.
    env.settings.drawerMode.value = DrawerMode.feeds;
    await resetFeeds();
    await repository.insert(
      FeedSubscription(url: 'https://example.com/news.xml'),
    );
    await repository.insert(
      FeedSubscription(url: 'https://example.com/music.xml'),
    );
    final FeedClient client = clientByUrl({
      'https://example.com/news.xml':
          ' <?xml version="1.0"?><rss version="2.0"><channel>'
          ' <title>News feed</title>'
          ' <item><title>News item</title>'
          ' <link>https://example.com/news-item</link></item>'
          ' </channel></rss>',
      'https://example.com/music.xml':
          ' <?xml version="1.0"?><rss version="2.0"><channel>'
          ' <title>Music feed</title>'
          ' <item><title>Music item</title>'
          ' <link>https://example.com/music-item</link></item>'
          ' </channel></rss>',
    });

    await tester.pumpWidget(
      wrap(FeedsPage(client: client, readerContentBuilder: readerStub)),
    );
    await tester.pumpAndSettle();

    expect(find.text('News item'), findsOneWidget);
    expect(find.text('Music item'), findsOneWidget);

    // The chevron button opens the source sheet (All + each
    // feed); picking the music feed filters the stream.
    await tester.tap(find.byIcon(Icons.keyboard_arrow_down).first);
    await tester.pumpAndSettle();
    expect(find.text('All feeds'), findsOneWidget);
    expect(find.text('Music feed'), findsOneWidget);
    await tester.ensureVisible(find.text('Music feed'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Music feed'));
    await tester.pumpAndSettle();

    expect(find.text('News item'), findsNothing);
    expect(find.text('Music item'), findsOneWidget);
  });

  testWidgets('the source selector lists Journals', (tester) async {
    await resetFeeds();
    await resetNotes();
    await repository.insert(
      FeedSubscription(url: 'https://example.com/news.xml'),
    );
    await insertJournal('Journal entry one');
    final FeedClient client = clientByUrl({
      'https://example.com/news.xml':
          ' <?xml version="1.0"?><rss version="2.0"><channel>'
          ' <title>News feed</title>'
          ' <item><title>News item</title>'
          ' <link>https://example.com/news-item</link></item>'
          ' </channel></rss>',
    });

    await tester.pumpWidget(
      wrap(FeedsPage(client: client, readerContentBuilder: readerStub)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.keyboard_arrow_down).first);
    await tester.pumpAndSettle();

    expect(find.text('All feeds'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Journals'),
      56,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Journals'), findsOneWidget);
    expect(find.text('Your journal entries'), findsOneWidget);
  });

  testWidgets('All merges journals chronologically among feed items', (
    tester,
  ) async {
    await resetFeeds();
    await resetNotes();
    await repository.insert(
      FeedSubscription(url: 'https://example.com/news.xml'),
    );
    // The journal sits between the two feed items by date:
    // newer item 2026-12-04, journal 2026-12-03, older item
    // 2026-12-02.
    await insertJournal(
      'Middle journal',
      updatedAt: DateTime.utc(2026, 12, 3, 12),
    );
    final FeedClient client = clientByUrl({
      'https://example.com/news.xml':
          ' <?xml version="1.0"?><rss version="2.0"><channel>'
          ' <title>News feed</title>'
          ' <item><title>Newer item</title>'
          ' <link>https://example.com/newer</link>'
          ' <pubDate>Fri, 04 Dec 2026 03:27:49 +0000</pubDate></item>'
          ' <item><title>Older item</title>'
          ' <link>https://example.com/older</link>'
          ' <pubDate>Wed, 02 Dec 2026 03:27:49 +0000</pubDate></item>'
          ' </channel></rss>',
    });

    await tester.pumpWidget(
      wrap(FeedsPage(client: client, readerContentBuilder: readerStub)),
    );
    await tester.pumpAndSettle();

    expect(find.byType(FeedItemCard), findsNWidgets(2));
    expect(find.byType(JournalEntryCard), findsOneWidget);
    final double newerTop = tester.getTopLeft(find.text('Newer item')).dy;
    final double journalTop = tester.getTopLeft(find.text('Middle journal')).dy;
    final double olderTop = tester.getTopLeft(find.text('Older item')).dy;
    expect(newerTop, lessThan(journalTop));
    expect(journalTop, lessThan(olderTop));
  });

  testWidgets('the Journals source shows only journals', (tester) async {
    await resetFeeds();
    await resetNotes();
    await repository.insert(
      FeedSubscription(url: 'https://example.com/news.xml'),
    );
    await insertJournal('Journal entry one');
    final FeedClient client = clientByUrl({
      'https://example.com/news.xml':
          ' <?xml version="1.0"?><rss version="2.0"><channel>'
          ' <title>News feed</title>'
          ' <item><title>News item</title>'
          ' <link>https://example.com/news-item</link></item>'
          ' </channel></rss>',
    });

    await tester.pumpWidget(
      wrap(FeedsPage(client: client, readerContentBuilder: readerStub)),
    );
    await tester.pumpAndSettle();

    expect(find.text('News item'), findsOneWidget);
    expect(find.text('Journal entry one'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.keyboard_arrow_down).first);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Journals'),
      56,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Journals'));
    await tester.pumpAndSettle();

    expect(find.text('News item'), findsNothing);
    expect(find.text('Journal entry one'), findsOneWidget);
    expect(find.byType(FeedItemCard), findsNothing);
    expect(find.byType(JournalEntryCard), findsOneWidget);
  });

  testWidgets('a single-feed source excludes journals', (tester) async {
    await resetFeeds();
    await resetNotes();
    await repository.insert(
      FeedSubscription(url: 'https://example.com/news.xml'),
    );
    await repository.insert(
      FeedSubscription(url: 'https://example.com/music.xml'),
    );
    await insertJournal('Journal entry one');
    final FeedClient client = clientByUrl({
      'https://example.com/news.xml':
          ' <?xml version="1.0"?><rss version="2.0"><channel>'
          ' <title>News feed</title>'
          ' <item><title>News item</title>'
          ' <link>https://example.com/news-item</link></item>'
          ' </channel></rss>',
      'https://example.com/music.xml':
          ' <?xml version="1.0"?><rss version="2.0"><channel>'
          ' <title>Music feed</title>'
          ' <item><title>Music item</title>'
          ' <link>https://example.com/music-item</link></item>'
          ' </channel></rss>',
    });

    await tester.pumpWidget(
      wrap(FeedsPage(client: client, readerContentBuilder: readerStub)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.keyboard_arrow_down).first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Music feed'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Music feed'));
    await tester.pumpAndSettle();

    expect(find.text('Music item'), findsOneWidget);
    expect(find.text('News item'), findsNothing);
    expect(find.text('Journal entry one'), findsNothing);
    expect(find.byType(JournalEntryCard), findsNothing);
  });

  testWidgets('category chips filter journals by their category', (
    tester,
  ) async {
    await resetFeeds();
    await resetNotes();
    await repository.insert(
      FeedSubscription(
        url: 'https://example.com/news.xml',
        category: FeedCategory.news,
      ),
    );
    await repository.insert(
      FeedSubscription(
        url: 'https://example.com/music.xml',
        category: FeedCategory.music,
      ),
    );
    await insertJournal('Journal entry one');
    final FeedClient client = clientByUrl({
      'https://example.com/news.xml':
          ' <?xml version="1.0"?><rss version="2.0"><channel>'
          ' <title>News feed</title>'
          ' <item><title>News item</title>'
          ' <link>https://example.com/news-item</link></item>'
          ' </channel></rss>',
      'https://example.com/music.xml':
          ' <?xml version="1.0"?><rss version="2.0"><channel>'
          ' <title>Music feed</title>'
          ' <item><title>Music item</title>'
          ' <link>https://example.com/music-item</link></item>'
          ' </channel></rss>',
    });

    await tester.pumpWidget(
      wrap(FeedsPage(client: client, readerContentBuilder: readerStub)),
    );
    await tester.pumpAndSettle();

    // Two categories are present, so the chips show. Picking
    // News hides the music items — and the journal too: since
    // build 2 journals carry their own feed category (general
    // here), so a category chip hides the ones filed under
    // another category.
    await tester.tap(find.text('News'));
    await tester.pumpAndSettle();

    expect(find.text('News item'), findsOneWidget);
    expect(find.text('Music item'), findsNothing);
    expect(find.text('Journal entry one'), findsNothing);
    expect(find.byType(JournalEntryCard), findsNothing);

    // Back to All: the journal is in the stream again.
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();

    expect(find.text('Journal entry one'), findsOneWidget);
    expect(find.byType(JournalEntryCard), findsOneWidget);
  });

  testWidgets('tapping a journal row opens the journal detail', (tester) async {
    await resetFeeds();
    await resetNotes();
    // No feeds at all: journals alone are still a stream.
    await insertJournal('Journal entry one');

    await tester.pumpWidget(
      wrap(FeedsPage(client: stubClient(), readerContentBuilder: readerStub)),
    );
    await tester.pumpAndSettle();

    expect(find.byType(JournalEntryCard), findsOneWidget);
    // ensureVisible only starts the scroll animation — settle
    // before the tap that follows it.
    await tester.ensureVisible(find.text('Journal entry one'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Journal entry one'));
    await tester.pumpAndSettle();

    expect(find.byType(JournalDetailPage), findsOneWidget);
  });

  testWidgets('the card shows the original tags and the like toggles', (
    tester,
  ) async {
    await resetFeeds();
    await repository.insert(
      FeedSubscription(url: 'https://example.com/news.xml'),
    );
    final FeedClient client = FeedClient(dio: stubDio(body: taggedRss));

    await tester.pumpWidget(
      wrap(FeedsPage(client: client, readerContentBuilder: readerStub)),
    );
    await tester.pumpAndSettle();

    // Original tags from the feed, on the first card.
    expect(find.text('furry'), findsOneWidget);
    expect(find.text('news'), findsOneWidget);
    // The second item carries no tags.
    expect(find.byType(Chip), findsNWidgets(2));

    await tester.tap(find.byTooltip('Add to favorites').first);
    await pumpUntil(
      tester,
      () => find.byTooltip('Remove from favorites').evaluate().isNotEmpty,
    );
    final FeedMark? mark = await studio.getFeedMark(
      'https://example.com/first',
    );
    expect(mark?.favorite, isTrue);
    expect(mark?.title, 'First item');

    // Tapping again unmarks — the empty mark row is deleted.
    await tester.tap(find.byTooltip('Remove from favorites').first);
    await pumpUntil(
      tester,
      () => find.byTooltip('Add to favorites').evaluate().isNotEmpty,
    );
    expect(await studio.getFeedMark('https://example.com/first'), isNull);
  });

  testWidgets('the "+" menu marks read, flags watch later and edits', (
    tester,
  ) async {
    await resetFeeds();
    await repository.insert(
      FeedSubscription(url: 'https://example.com/news.xml'),
    );
    final FeedClient client = FeedClient(dio: stubDio(body: taggedRss));

    await tester.pumpWidget(
      wrap(FeedsPage(client: client, readerContentBuilder: readerStub)),
    );
    await tester.pumpAndSettle();

    Future<void> openMenu() async {
      await tester.tap(find.byTooltip('Save options').first);
      await tester.pumpAndSettle();
    }

    await openMenu();
    await tester.tap(find.text('Mark as read'));
    await pumpUntil(
      tester,
      () async =>
          (await studio.getFeedMark('https://example.com/first'))?.read == true,
    );
    expect(
      (await studio.getFeedMark('https://example.com/first'))?.read,
      isTrue,
    );

    await openMenu();
    await tester.tap(find.text('Watch Later'));
    await pumpUntil(
      tester,
      () async =>
          (await studio.getFeedMark('https://example.com/first'))?.watchLater ==
          true,
    );
    expect(
      (await studio.getFeedMark('https://example.com/first'))?.watchLater,
      isTrue,
    );

    await openMenu();
    await tester.tap(find.text('Edit tags and notes'));
    await tester.pumpAndSettle();
    expect(find.text('Edit tags and notes'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'handmade, test');
    await tester.enterText(find.byType(TextField).last, 'My note here');
    await tester.tap(find.text('Save'));
    // Wait for the dialog to close, not just for the note text:
    // the dialog's own Note field holds 'My note here' too, so
    // waiting on the text breaks out while the dialog is open
    // and the card + field both match.
    await pumpUntil(tester, () => find.text('Save').evaluate().isEmpty);
    await tester.pumpAndSettle();

    // The note shows at the bottom of the card; the manual tag
    // shows next to the original ones, marked with a pencil.
    expect(find.text('My note here'), findsOneWidget);
    expect(find.text('handmade'), findsOneWidget);
    expect(find.text('test'), findsOneWidget);
    final FeedMark? mark = await studio.getFeedMark(
      'https://example.com/first',
    );
    expect(mark?.customTags, ['handmade', 'test']);
    expect(mark?.notes, 'My note here');
  });

  testWidgets('UsefulPagesPage shows the empty state with an Add button', (
    tester,
  ) async {
    await tester.pumpWidget(wrap(const UsefulPagesPage()));
    await tester.pumpAndSettle();
    expect(find.text('No useful pages yet'), findsOneWidget);
    expect(find.text('Add a page'), findsOneWidget);
  });

  testWidgets('FeedsSearchPage shows both tabs and the query field', (
    tester,
  ) async {
    await tester.pumpWidget(wrap(const FeedsSearchPage()));
    await tester.pumpAndSettle();
    expect(find.text('Feed items'), findsOneWidget);
    expect(find.text('Wikis'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('FeedsSearchPage opens on the Wikis tab when asked', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(const FeedsSearchPage(initialTab: FeedsSearchTab.wikis)),
    );
    await tester.pumpAndSettle();
    final TabController controller = DefaultTabController.of(
      tester.element(find.byType(TabBar)),
    );
    expect(controller.index, 1);
  });
}
