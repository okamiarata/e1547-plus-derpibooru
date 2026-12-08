import 'package:dio/dio.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// The second dropdowns: Reddit saved subreddits next to the
/// source switcher, and Telegram saved channels in Feeds
/// (add with the NSFW checkbox, delete per entry, text post
/// with no placeholder image).
void main() {
  const String preview = '''
<html><head><meta property="og:title" content="Furry Art Daily"></head>
<body>
<div class="tgme_channel_info">
  <div class="tgme_channel_info_header_title"><span>Furry Art Daily</span></div>
</div>
<div class="tgme_widget_message" data-post="furryartdaily/10">
  <div class="tgme_widget_message_text">Morning sketch</div>
  <time datetime="2026-12-07T10:00:00+00:00">10:00</time>
</div>
</body></html>
''';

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

  FeedClient stubClient() {
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) => handler.resolve(
          Response<String>(
            requestOptions: options,
            data: preview,
            statusCode: 200,
          ),
        ),
      ),
    );
    return FeedClient(dio: dio, telegramDelay: (_) async {});
  }

  /// Drift writes are real async: pump in runAsync until the
  /// sheet/dialog animations and writes settle.
  Future<void> settleReal(WidgetTester tester) async {
    await tester.runAsync(() async {
      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pump();
  }

  testWidgets('reddit second dropdown lists, adds and deletes', (tester) async {
    final IdentityClient identities = IdentityClient(database: env.sqlite);
    late final Identity identity;
    await tester.runAsync(() async {
      identity = await identities.add(
        IdentityRequest(
          host: 'https://www.reddit.com',
          headers: redditAddSavedSubreddit(
            {redditSubredditHeader: 'furry'},
            name: 'yiff',
            nsfw: true,
          ),
        ),
      );
      // The add above selected yiff; select furry for the button.
      await identities.activate(identity.id);
      await identities.replace(
        identity.copyWith(
          headers: redditSelectSavedSubreddit(identity.headers, 'furry'),
        ),
      );
    });
    await tester.pumpWidget(
      env.app(
        const Scaffold(body: IdentitySwitcherButton()),
        providers: [
          ChangeNotifierProvider<IdentityClient>.value(value: identities),
        ],
      ),
    );
    await settleReal(tester);
    expect(find.text('r/furry'), findsOneWidget);

    await tester.tap(find.text('r/furry'));
    await settleReal(tester);
    expect(find.text('Subreddits'), findsOneWidget);
    expect(find.text('r/yiff'), findsOneWidget);
    expect(find.text('NSFW'), findsOneWidget);

    // Delete yiff from the sheet.
    await tester.tap(find.byTooltip('Remove r/yiff'));
    await settleReal(tester);
    expect(find.text('r/yiff'), findsNothing);

    // Deleting the last saved subreddit is an exact guard.
    await tester.tap(find.byTooltip('Remove r/furry'));
    await settleReal(tester);
    expect(find.textContaining('Keep at least one'), findsOneWidget);

    // Add one back with the NSFW checkbox.
    await tester.tap(find.text('Add subreddit'));
    await settleReal(tester);
    await tester.enterText(find.byType(TextField), 'yiff');
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await settleReal(tester);
    Identity? stored;
    await tester.runAsync(() async {
      stored = await identities.getOrNull(identity.id);
    });
    expect(redditConfiguredSubreddit(stored!.headers), 'yiff');
    expect(redditSubredditIsNsfw(stored!.headers, 'yiff'), isTrue);
  });

  testWidgets('telegram channel in feeds: card, sheet, delete', (tester) async {
    await tester.runAsync(() async {
      for (final FeedSubscription feed in await repository.all()) {
        await repository.delete(feed.id!);
      }
      await repository.insert(
        FeedSubscription(
          url: 'https://t.me/s/furryartdaily',
          title: 'Furry Art Daily',
          nsfw: true,
        ),
      );
    });
    await tester.pumpWidget(
      env.app(
        FeedsPage(manage: false, client: stubClient()),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester);
    // Text post card with the NSFW mark and no header image.
    expect(find.text('Morning sketch'), findsWidgets);
    expect(find.widgetWithText(Chip, 'NSFW'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.telegram).first);
    await settleReal(tester);
    expect(find.text('Telegram channels'), findsOneWidget);
    expect(find.text('@furryartdaily • NSFW'), findsOneWidget);

    await tester.tap(find.byTooltip('Remove @furryartdaily'));
    await settleReal(tester);
    expect(find.text('No Telegram channels yet'), findsOneWidget);
    await tester.runAsync(() async {
      expect(await repository.all(), isEmpty);
    });
  });

  testWidgets('telegram sheet starts empty and adds a channel', (tester) async {
    await tester.runAsync(() async {
      for (final FeedSubscription feed in await repository.all()) {
        await repository.delete(feed.id!);
      }
    });
    await tester.pumpWidget(
      env.app(
        FeedsPage(manage: false, client: stubClient()),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester);
    await tester.tap(find.byIcon(Icons.telegram).first);
    await settleReal(tester);
    expect(find.text('No Telegram channels yet'), findsOneWidget);

    await tester.tap(find.text('Add Telegram channel'));
    await settleReal(tester);
    await tester.enterText(find.byType(TextField), '@furryartdaily');
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await settleReal(tester);
    expect(find.text('@furryartdaily • NSFW'), findsOneWidget);
    await tester.runAsync(() async {
      final List<FeedSubscription> feeds = await repository.all();
      expect(feeds.single.url, 'https://t.me/s/furryartdaily');
      expect(feeds.single.nsfw, isTrue);
    });
  });
}
