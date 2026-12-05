import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/harness.dart';
import '../../_support/images.dart';
import '../../_support/video.dart';

/// Widget tests for the Yerf artist browser ([YerfArtistsPage]).
///
/// No mocking framework in the repo: like `yerf_test.dart`, the
/// client talks to a local [HttpServer] serving the yerf fixtures
/// (`test/post/data/fixtures/yerf/`), while the identity host stays
/// `yerf.metafur.org` — the client branches on the identity host
/// and fetches relative paths through its Dio.
///
/// `TestEnvironment` is NOT used here: its client is built on the
/// FakeE621 host, so `_isYerf` is false and `yerfArtists()` throws.
/// The client is built the `route_test.dart` way instead.
void main() {
  late HttpServer server;
  late Client client;
  late ValueNotifier<Traits> traits;
  late AppDatabase sqlite;
  late Settings settings;
  late VideoService videos;
  int inFlight = 0;
  bool failIndex = false;

  setUpAll(() async {
    await initializeTestApp();
    sqlite = AppDatabase(NativeDatabase.memory());
  });

  tearDownAll(() => sqlite.close());

  String loadHtml(String name) =>
      File('test/post/data/fixtures/yerf/$name').readAsStringSync();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    settings = Settings(await SharedPreferences.getInstance());
    videos = fakeVideoService();
    traits = ValueNotifier(
      const Traits(
        id: 1,
        userId: null,
        denylist: [],
        homeTags: '',
        avatar: null,
        perPage: null,
      ),
    );
    failIndex = false;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest request) async {
      request.response.headers.contentType = ContentType.html;
      switch (request.uri.path) {
        case '/':
          request.response.write(loadHtml('front.html'));
        case '/mincmary':
          request.response.write(loadHtml('artist-mincmary.html'));
        case '/addison':
          // Addison is in the 8-entry index fixture; mincmary is
          // not — the tap test needs an index entry's gallery, so
          // the mincmary gallery fixture stands in for it.
          request.response.write(loadHtml('artist-mincmary.html'));
        case '/yerfartists':
          if (failIndex) {
            request.response.statusCode = HttpStatus.internalServerError;
            request.response.write('error');
          } else {
            request.response.write(loadHtml('artists.html'));
          }
        default:
          request.response.statusCode = HttpStatus.notFound;
          request.response.write('not found');
      }
      await request.response.close();
    });
    client = Client(
      identity: const Identity(
        id: 1,
        host: 'https://yerf.metafur.org',
        username: null,
        headers: null,
      ),
      traits: traits,
      storage: AppStorage(
        preferences: await SharedPreferences.getInstance(),
        temporaryFiles: '.',
        queryCache: CachedQuery.asNewInstance()
          ..config(
            config: const GlobalQueryConfig(
              cacheDuration: Duration(milliseconds: 1),
            ),
          ),
        sqlite: sqlite,
      ),
    );
    // The Dio talks to the local server; the identity host is
    // what the client branches on.
    client.dio.options.baseUrl = 'http://127.0.0.1:${server.port}';
    inFlight = 0;
    client.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          inFlight++;
          handler.next(options);
        },
        onResponse: (response, handler) {
          inFlight--;
          handler.next(response);
        },
        onError: (error, handler) {
          inFlight--;
          handler.next(error);
        },
      ),
    );
  });

  tearDown(() async {
    traits.dispose();
    videos.dispose();
    client.dio.close();
    await server.close(force: true);
  });

  /// Lets the in-flight requests land, the route_test.dart way:
  /// plain `pumpAndSettle` alone does not settle real network.
  Future<void> settle(WidgetTester tester) async {
    for (int round = 0; round < 100; round++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await tester.pump();
      if (round >= 5 && inFlight == 0) break;
    }
  }

  Future<void> pumpPage(WidgetTester tester) async {
    // The 8-row index plus the search field and app bar do not
    // fit the default 800x600 surface: the last row is never
    // built by the lazy ListView, so the list assertions would
    // see only 7 tiles. A taller surface builds all 8.
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final AnyRouteObserver routeObserver = AnyRouteObserver();
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<Client>.value(value: client),
            Provider<Settings>.value(value: settings),
            Provider<BaseCacheManager>.value(
              value: const NoImageCacheManager(),
            ),
            Provider<AnyRouteObserver>.value(value: routeObserver),
            ChangeNotifierProvider<VideoService>.value(value: videos),
          ],
          child: MaterialApp(
            theme: AppTheme.dark.data,
            localizationsDelegates: testLocalizations,
            navigatorObservers: [routeObserver],
            home: const YerfArtistsPage(),
          ),
        ),
      );
      await settle(tester);
    });
    await tester.pump();
  }

  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.runAsync(() async {
      await tester.tap(finder);
      await tester.pump();
      await settle(tester);
    });
    await tester.pump();
  }

  displayTest('lists the artist index', (tester) async {
    await pumpPage(tester);

    expect(find.text('A. Ann Magnotte (KrazyKlaws)'), findsOneWidget);
    expect(find.text('Addison'), findsOneWidget);
    expect(find.byType(ListTile), findsNWidgets(8));
    // Contact-style rows: a circle avatar with initials, no
    // thumbnails anywhere in the list.
    expect(
      find.descendant(of: find.byType(ListView), matching: find.byType(Image)),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(ListTile).first,
        matching: find.text('AA'),
      ),
      findsOneWidget,
    );
  });

  displayTest('the search field filters by name, alias and case', (
    tester,
  ) async {
    await pumpPage(tester);

    final Finder field = find.byType(TextField);
    await tester.enterText(field, 'krazy');
    await tester.pump();
    expect(find.text('A. Ann Magnotte (KrazyKlaws)'), findsOneWidget);
    expect(find.text('Addison'), findsNothing);
    expect(find.byType(ListTile), findsNWidgets(1));

    // The alias in parentheses matches.
    await tester.enterText(field, 'krazyklaws');
    await tester.pump();
    expect(find.text('A. Ann Magnotte (KrazyKlaws)'), findsOneWidget);
    expect(find.byType(ListTile), findsNWidgets(1));

    // Case-insensitive.
    await tester.enterText(field, 'ADDISON');
    await tester.pump();
    expect(find.text('Addison'), findsOneWidget);
    expect(find.text('A. Ann Magnotte (KrazyKlaws)'), findsNothing);

    // No match is its own state, not the error state.
    await tester.enterText(field, 'zzz-no-such-artist');
    await tester.pump();
    expect(find.text('No artists match "zzz-no-such-artist"'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);

    // Clearing restores the full list.
    await tester.enterText(field, '');
    await tester.pump();
    expect(find.byType(ListTile), findsNWidgets(8));
  });

  displayTest('tapping an artist opens their gallery grid', (tester) async {
    await pumpPage(tester);

    await tapAndSettle(tester, find.text('Addison'));

    expect(find.byType(PostsPage), findsOneWidget);
    // The gallery is the existing grid flow, fed by the
    // artist-mincmary fixture standing in for /addison.
    expect(find.byType(PostImageTile), findsNWidgets(3));
  });

  displayTest('a failing index shows the error state, Try again reloads', (
    tester,
  ) async {
    failIndex = true;
    await pumpPage(tester);

    expect(find.textContaining('Yerf did not answer'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.byType(ListTile), findsNothing);

    failIndex = false;
    await tapAndSettle(tester, find.text('Try again'));

    expect(find.text('A. Ann Magnotte (KrazyKlaws)'), findsOneWidget);
    expect(find.byType(ListTile), findsNWidgets(8));
  });
}
