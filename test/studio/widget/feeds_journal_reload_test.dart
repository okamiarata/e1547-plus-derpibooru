import 'dart:async';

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

/// The Feeds stream's journal-only reload (round 25, agent G
/// item 9): a journal edited in its detail page resurfaces in
/// the stream — retitled — WITHOUT refetching any feed. The
/// fetch count proves it: the stub client is hit once, on the
/// first load, and never again for the journal edit.
///
/// No live reads: the feed answers from a stub Dio, the journal
/// lives in the in-memory database.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late FeedRepository feeds;
  late StudioRepository studio;
  late int journalId;
  int fetchCount = 0;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    feeds = FeedRepository(database: env.sqlite);
    studio = StudioRepository(database: env.sqlite);

    await feeds.insert(
      FeedSubscription(url: 'https://example.com/feed.xml', title: 'Test feed'),
    );
    journalId = await studio.insertNote(
      StudioNote(title: 'Original title', type: StudioNoteType.journal),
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

  /// A client answering every feed URL with one dated item,
  /// counting every fetch.
  FeedClient countingClient() {
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          fetchCount++;
          return handler.resolve(
            Response<String>(
              requestOptions: options,
              data:
                  ' <?xml version="1.0"?><rss version="2.0"><channel>'
                  ' <title>Test feed</title>'
                  ' <item><title>First item</title>'
                  ' <link>https://example.com/first</link>'
                  ' <description>A first summary.</description>'
                  ' <pubDate>Wed, 02 Dec 2026 03:27:49 +0000</pubDate></item>'
                  ' </channel></rss>',
              statusCode: 200,
            ),
          );
        },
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

  testWidgets('editing a journal reloads it without refetching feeds', (
    tester,
  ) async {
    await tester.pumpWidget(
      env.app(
        FeedsPage(client: countingClient()),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await pumpUntil(
      tester,
      () =>
          find.text('Original title').evaluate().isNotEmpty &&
          find.text('First item').evaluate().isNotEmpty,
    );
    expect(find.text('Original title'), findsOneWidget);
    expect(find.text('First item'), findsOneWidget);
    expect(fetchCount, 1);

    final StudioNote? journal = await studio.getNote(journalId);
    await studio.updateNote(journal!.copyWith(title: 'Edited title'));
    await pumpUntil(
      tester,
      () => find.text('Edited title').evaluate().isNotEmpty,
    );
    expect(find.text('Edited title'), findsOneWidget);
    expect(find.text('Original title'), findsNothing);
    // Still one fetch: the journal reload is local only.
    expect(fetchCount, 1);
    expect(find.text('First item'), findsOneWidget);
  });
}
