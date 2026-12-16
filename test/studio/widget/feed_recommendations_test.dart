import 'dart:async';
import 'dart:io';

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

/// Widget tests for the Recommended section in the add-feed
/// dialog: choosing a source opens its field, NSFW mark,
/// category and Add button directly below that source.
/// Same harness as `feeds_widget_test.dart`.
void main() {
  String loadXml(String name) =>
      File('test/studio/data/fixtures/feeds/$name').readAsStringSync();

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

  /// A Dio answering each feed URL with its own body.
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

  Future<void> resetFeeds() async {
    for (final FeedSubscription feed in await repository.all()) {
      await repository.delete(feed.id!);
    }
  }

  Future<void> openAddDialog(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Add a feed'));
    await tester.pumpAndSettle();
    expect(find.text('Recommended'), findsOneWidget);
  }

  testWidgets('the add dialog shows the Recommended section', (tester) async {
    await resetFeeds();
    await tester.pumpWidget(wrap(const FeedsManagePage()));
    await tester.pumpAndSettle();

    await openAddDialog(tester);

    // Source feeds are grouped in collapsible menus; Tailspace
    // stays hidden without a manually added Custom Host identity
    // (never a preset/recommendation).
    expect(find.text('FurAffinity Feeds'), findsOneWidget);
    expect(find.text('DeviantArt Feeds'), findsOneWidget);
    expect(find.text('SoFurry Feeds'), findsOneWidget);
    expect(find.text('Tailspace Feeds'), findsNothing);
    // §544/§545: itch.io and Newgrounds feeds are grouped
    // in collapsible menus like SoFurry, never loose cards.
    expect(find.text('itch.io Newest Games'), findsNothing);
    expect(find.text('itch.io user'), findsNothing);
    expect(find.text('Newgrounds Weekly Top 10'), findsNothing);
    await tester.ensureVisible(find.text('itch.io Feeds'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('itch.io Feeds'));
    await tester.pumpAndSettle();
    expect(find.text('itch.io Newest Games'), findsOneWidget);
    expect(find.text('itch.io Featured Games'), findsOneWidget);
    expect(find.text('itch.io Newest Tools'), findsOneWidget);
    expect(find.text('itch.io Newest Comics'), findsOneWidget);
    expect(find.text('itch.io Devlogs'), findsOneWidget);
    expect(find.text('itch.io user'), findsOneWidget);
    expect(find.text('itch.io tag'), findsOneWidget);
    expect(find.text('itch.io project devlog'), findsOneWidget);
    expect(find.text('itch.io devlogs by classification'), findsOneWidget);
    await tester.ensureVisible(find.text('itch.io Feeds'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('itch.io Feeds'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Newgrounds Feeds'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Newgrounds Feeds'));
    await tester.pumpAndSettle();
    expect(find.text('Newgrounds Weekly Top 10'), findsOneWidget);
    expect(find.text('Newgrounds Site News'), findsOneWidget);
    expect(find.text('Newgrounds Daily Top 5'), findsOneWidget);
    expect(find.text('Newgrounds Latest Submissions'), findsOneWidget);
    expect(find.text('Newgrounds Weekly Audio Top 5'), findsOneWidget);
    await tester.ensureVisible(find.text('Newgrounds Feeds'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Newgrounds Feeds'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('DeviantArt Feeds'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('DeviantArt Feeds'));
    await tester.pumpAndSettle();
    expect(find.text('DeviantArt Watch'), findsOneWidget);
    await tester.tap(find.text('DeviantArt Feeds'));
    await tester.pumpAndSettle();

    // Fixed cards and resolver cards, above the manual form.
    expect(find.text('Flayrah'), findsOneWidget);
    expect(find.text('Horse Music Herald'), findsOneWidget);
    expect(find.text('More sources'), findsOneWidget);
    expect(find.text('YouTube channel'), findsOneWidget);
    expect(find.text('SoundCloud user'), findsOneWidget);
    await tester.ensureVisible(find.text('Pinterest board / profile'));
    await tester.pumpAndSettle();
    expect(find.text('Pinterest board / profile'), findsOneWidget);
    // No form sits at the bottom: the custom source is the
    // last card and only expands when chosen.
    expect(find.text('Add a custom feed'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('RSS 2.0, Atom, RDF (RSS 1.0), JSON Feed'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('RSS 2.0, Atom, RDF (RSS 1.0), JSON Feed'),
      findsOneWidget,
    );
    expect(find.text('Feed URL'), findsNothing);
    expect(find.text('Category'), findsNothing);
    expect(find.text('NSFW'), findsNothing);
    // Recency notes show on the cards.
    expect(find.textContaining('Last post May 2026'), findsOneWidget);
  });

  testWidgets('FANBOX form is bounded on a narrow phone', (tester) async {
    // Phone 2026-12-12: selecting pixivFANBOX left a huge
    // grey blank under the card, form unreachable.
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await resetFeeds();
    await tester.pumpWidget(wrap(const FeedsManagePage()));
    await tester.pumpAndSettle();
    await openAddDialog(tester);
    await tester.ensureVisible(find.text('Pixiv Feeds'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pixiv Feeds'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('pixivFANBOX'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('pixivFANBOX'));
    await tester.pumpAndSettle();
    final Finder field = find.byType(TextField);
    expect(field, findsOneWidget);
    expect(tester.getSize(field).height, lessThanOrEqualTo(64));
    expect(find.text('Creator URL, @creator or creatorId'), findsOneWidget);
    await tester.ensureVisible(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('Add'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
  });

  testWidgets('choosing a fixed card expands inline, then subscribes', (
    tester,
  ) async {
    await resetFeeds();
    final FeedClient client = clientByUrl({
      'https://www.flayrah.com/rss.xml': loadXml('rss-flayrah.xml'),
    });
    await tester.pumpWidget(wrap(FeedsManagePage(client: client)));
    await tester.pumpAndSettle();

    await openAddDialog(tester);

    await tester.ensureVisible(find.text('Flayrah'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Flayrah'));
    await tester.pumpAndSettle();
    expect(find.text('NSFW'), findsOneWidget);
    expect(find.text('Category'), findsOneWidget);
    await tester.ensureVisible(find.text('Add'));
    await tester.tap(find.text('Add'));
    await pumpUntil(
      tester,
      () async => (await repository.all()).any(
        (feed) => feed.url == 'https://www.flayrah.com/rss.xml',
      ),
    );

    final List<FeedSubscription> feeds = await repository.all();
    expect(feeds, hasLength(1));
    expect(feeds.single.url, 'https://www.flayrah.com/rss.xml');
    expect(feeds.single.category, FeedCategory.news);
    expect(feeds.single.title, 'flayrah - furry food for thought');
    // The dialog closed and the manage page confirms the add.
    await tester.pumpAndSettle();
    expect(find.text('Recommended'), findsNothing);
    expect(find.text('Feed added'), findsOneWidget);
  });

  testWidgets('tapping an already-subscribed card shows the error', (
    tester,
  ) async {
    await resetFeeds();
    await repository.insert(
      FeedSubscription(
        url: 'https://www.flayrah.com/rss.xml',
        category: FeedCategory.news,
      ),
    );
    final FeedClient client = clientByUrl({
      'https://www.flayrah.com/rss.xml': loadXml('rss-flayrah.xml'),
    });
    await tester.pumpWidget(wrap(FeedsManagePage(client: client)));
    await tester.pumpAndSettle();

    await openAddDialog(tester);

    await tester.ensureVisible(find.text('Flayrah'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Flayrah'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add'));
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(find.text('That feed is already subscribed.'), findsOneWidget);
    expect((await repository.all()), hasLength(1));
  });

  testWidgets('a resolver card opens its input, then subscribes', (
    tester,
  ) async {
    await resetFeeds();
    const String channelPage =
        '<html><head><link rel="canonical" href="https://www.youtube.com/channel/UC_x5XG1OV2P6uZZ5FSM9Ttw"></head><body></body></html>';
    final FeedClient client = clientByUrl({
      'https://www.youtube.com/@GoogleDevelopers': channelPage,
      'https://www.youtube.com/feeds/videos.xml?channel_id=UC_x5XG1OV2P6uZZ5FSM9Ttw':
          loadXml('atom-youtube.xml'),
    });
    await tester.pumpWidget(wrap(FeedsManagePage(client: client)));
    await tester.pumpAndSettle();

    await openAddDialog(tester);

    // No input yet: the resolver row only opens on tap.
    expect(find.text('Channel URL, @handle or playlist'), findsNothing);

    await tester.ensureVisible(find.text('YouTube channel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('YouTube channel'));
    await tester.pumpAndSettle();

    expect(find.text('Channel URL, @handle or playlist'), findsOneWidget);
    expect(find.text('NSFW'), findsOneWidget);
    expect(find.text('Category'), findsOneWidget);
    expect(find.text('Add'), findsOneWidget);

    final Finder input = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.labelText == 'Channel URL, @handle or playlist',
    );
    await tester.enterText(input, 'https://www.youtube.com/@GoogleDevelopers');
    await tester.ensureVisible(find.text('Add'));
    await tester.tap(find.text('Add'));
    await pumpUntil(
      tester,
      () async => (await repository.all()).any(
        (feed) => feed.url.contains('feeds/videos.xml'),
      ),
    );

    final List<FeedSubscription> feeds = await repository.all();
    expect(feeds, hasLength(1));
    expect(
      feeds.single.url,
      'https://www.youtube.com/feeds/videos.xml?channel_id=UC_x5XG1OV2P6uZZ5FSM9Ttw',
    );
    expect(feeds.single.category, FeedCategory.videos);
    await tester.pumpAndSettle();
    expect(find.text('Recommended'), findsNothing);
  });

  testWidgets('a resolver that cannot resolve shows an error', (tester) async {
    await resetFeeds();
    final FeedClient client = clientByUrl({});
    await tester.pumpWidget(wrap(FeedsManagePage(client: client)));
    await tester.pumpAndSettle();

    await openAddDialog(tester);

    await tester.ensureVisible(find.text('SoundCloud user'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SoundCloud user'));
    await tester.pumpAndSettle();

    expect(find.text('SoundCloud username'), findsOneWidget);

    final Finder input = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.labelText == 'SoundCloud username',
    );
    await tester.enterText(input, 'nobody-here');
    await tester.ensureVisible(find.text('Add'));
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Could not resolve that soundcloud username'),
      findsOneWidget,
    );
    expect((await repository.all()), isEmpty);
  });
  testWidgets('Pinterest card converts a board link to its .rss (§206)', (
    tester,
  ) async {
    await resetFeeds();
    final FeedClient client = clientByUrl({
      'https://www.pinterest.com/okami/furry-art.rss': loadXml(
        'rss-flayrah.xml',
      ),
    });
    await tester.pumpWidget(wrap(FeedsManagePage(client: client)));
    await tester.pumpAndSettle();
    await openAddDialog(tester);

    await tester.ensureVisible(find.text('Pinterest board / profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pinterest board / profile'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Public boards only'), findsOneWidget);
    final Finder input = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.labelText == 'Board or profile link',
    );
    await tester.enterText(input, 'https://www.pinterest.com/okami/furry-art/');
    await tester.ensureVisible(find.text('Add'));
    await tester.tap(find.text('Add'));
    await pumpUntil(
      tester,
      () async => (await repository.all()).any(
        (feed) => feed.url == 'https://www.pinterest.com/okami/furry-art.rss',
      ),
    );
    expect((await repository.all()).single.category, FeedCategory.general);
  });

  testWidgets('custom feed expands at the end with URL, NSFW and category', (
    tester,
  ) async {
    await resetFeeds();
    final FeedClient client = clientByUrl({
      'https://www.flayrah.com/rss.xml': loadXml('rss-flayrah.xml'),
    });
    await tester.pumpWidget(wrap(FeedsManagePage(client: client)));
    await tester.pumpAndSettle();

    await openAddDialog(tester);
    await tester.ensureVisible(find.text('Add a custom feed'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add a custom feed'));
    await tester.pumpAndSettle();

    expect(find.text('Feed URL'), findsOneWidget);
    expect(find.text('NSFW'), findsOneWidget);
    expect(find.text('Category'), findsOneWidget);
    final Finder input = find.byWidgetPredicate(
      (widget) =>
          widget is TextField && widget.decoration?.labelText == 'Feed URL',
    );
    await tester.enterText(input, 'https://www.flayrah.com/rss.xml');
    await tester.ensureVisible(find.text('Add'));
    await tester.tap(find.text('Add'));
    await pumpUntil(
      tester,
      () async => (await repository.all()).any(
        (feed) => feed.url == 'https://www.flayrah.com/rss.xml',
      ),
    );
    expect((await repository.all()).single.category, FeedCategory.general);
  });
}
