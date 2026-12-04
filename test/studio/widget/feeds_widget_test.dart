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

  /// The subscriptions left behind by an earlier test, so each
  /// test below starts from an empty feed list (the sqlite
  /// database is shared by the whole file).
  Future<void> resetFeeds() async {
    for (final FeedSubscription feed in await repository.all()) {
      await repository.delete(feed.id!);
    }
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

  testWidgets('FeedsPage home variant hides the manage button', (tester) async {
    await tester.pumpWidget(wrap(const FeedsPage(manage: false)));
    await tester.pumpAndSettle();
    expect(find.text('No feeds yet'), findsOneWidget);
    expect(find.byTooltip('Manage feeds'), findsNothing);
    expect(find.byTooltip('Refresh feeds'), findsOneWidget);
  });

  testWidgets('the layout toggle switches list and grid and persists', (
    tester,
  ) async {
    await resetFeeds();
    await repository.insert(
      FeedSubscription(
        url: 'https://example.com/news.xml',
        category: FeedCategory.news,
      ),
    );
    env.settings.feedLayout.value = FeedLayout.list;

    await tester.pumpWidget(
      wrap(FeedsPage(client: stubClient(), readerContentBuilder: readerStub)),
    );
    await tester.pumpAndSettle();

    // List by default: rows, no grid.
    expect(find.byType(GridView), findsNothing);
    expect(
      find.text(
        'New Anthrodam Constructs The First Furry Convention in New York City',
      ),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('Show as grid'));
    await tester.pumpAndSettle();
    expect(env.settings.feedLayout.value, FeedLayout.grid);
    expect(find.byType(GridView), findsWidgets);

    await tester.tap(find.byTooltip('Show as list'));
    await tester.pumpAndSettle();
    expect(env.settings.feedLayout.value, FeedLayout.list);
    expect(find.byType(GridView), findsNothing);
  });

  testWidgets('grid cards show the item image when the feed provides one', (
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
    env.settings.feedLayout.value = FeedLayout.grid;
    final FeedClient client = FeedClient(
      dio: stubDio(body: loadXml('atom-youtube.xml')),
    );

    await tester.pumpWidget(
      wrap(FeedsPage(client: client, readerContentBuilder: readerStub)),
    );
    await tester.pumpAndSettle();

    expect(find.byType(GridView), findsWidgets);
    // The YouTube fixture carries media:thumbnail images.
    expect(find.byType(CachedNetworkImage), findsWidgets);

    env.settings.feedLayout.value = FeedLayout.list;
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
    env.settings.feedLayout.value = FeedLayout.list;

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
    env.settings.feedLayout.value = FeedLayout.list;

    await tester.pumpWidget(
      wrap(FeedsPage(client: stubClient(), readerContentBuilder: readerStub)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Grand Theft Fursuit Design'));
    await tester.pumpAndSettle();

    expect(find.byType(FeedReaderPage), findsOneWidget);
    expect(find.text('reader:Grand Theft Fursuit Design'), findsOneWidget);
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
