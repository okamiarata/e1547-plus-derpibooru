import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';
import '../../_support/images.dart';

/// Drawer navigation tests for the feeds group: one entry per
/// feed category plus Wiki, all visible only in feeds mode.
/// The category entries open FeedsPage pre-filtered, the Wiki
/// entry opens the feeds search on the Wikis tab, and the open
/// entry shows as selected in the drawer.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late RouterDrawerController controller;
  late IdentityClient identities;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    // The viewer drawer reads the identity for the Profile
    // entry (hidden for guests), so the test needs an active
    // one — a signed-in 'tester' on the fake server.
    identities = IdentityClient(database: env.sqlite);
    final Identity tester = await identities.add(
      IdentityRequest(host: env.fake.url, username: 'tester'),
    );
    await identities.activate(tester.id);
  });

  tearDownAll(() async {
    identities.dispose();
    await env.dispose();
  });

  setUp(() {
    controller = RouterDrawerController(destinations: rootDestintations);
  });

  Widget wrap() => MultiProvider(
    providers: [
      // The viewer HomePage reads Client; the drawer and the
      // pages mirror what TestEnvironment.app provides.
      Provider<Client>.value(value: env.client),
      Provider<Settings>.value(value: env.settings),
      ChangeNotifierProvider<RouterDrawerController>.value(value: controller),
      ChangeNotifierProvider<IdentityClient>.value(value: identities),
      Provider<AppStorage>.value(value: storage),
      Provider<BaseCacheManager>.value(value: const NoImageCacheManager()),
      Provider<AnyRouteObserver>.value(value: env.routeObserver),
      ChangeNotifierProvider<VideoService>.value(value: env.videos),
    ],
    child: MaterialApp(initialRoute: '/feeds', routes: controller.routes),
  );

  Future<void> openDrawer(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
  }

  testWidgets('feeds mode shows all seven categories plus Wiki', (
    tester,
  ) async {
    env.settings.drawerMode.value = DrawerMode.feeds;
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();
    await openDrawer(tester);

    // 'Feeds' is both the app bar title and the drawer entry —
    // check it first, while it is still at the top of the
    // drawer (later entries scroll it out of the tree).
    expect(
      find.ancestor(of: find.text('Feeds'), matching: find.byType(ListTile)),
      findsOneWidget,
    );
    // The drawer ListView only builds visible entries, so each
    // name is scrolled into view before asserting it (the
    // last entries sit below the fold at the test size).
    for (final String name in [
      'News',
      'Music',
      'Videos',
      'Projects',
      'Games',
      'Community',
      'General',
      'Wiki',
    ]) {
      await tester.scrollUntilVisible(find.text(name), 200);
      expect(find.text(name), findsOneWidget);
    }
  });

  /// A bare Scaffold holding just the drawer: the route-based
  /// app cannot be used for the viewer-mode check, because
  /// Navigator builds the '/' ancestor first and in viewer mode
  /// that is the real HomePage — its post feed registers
  /// cached_query queries whose 1ms delayed-delete timers are
  /// created by the framework's post-test tree reset and can
  /// never fire (the same FakeAsync friction behind the two
  /// known route_test failures). The drawer entries depend only
  /// on the mode, so a bare drawer tests exactly the hiding.
  Widget wrapDrawerOnly() => MultiProvider(
    providers: [
      Provider<Client>.value(value: env.client),
      Provider<Settings>.value(value: env.settings),
      ChangeNotifierProvider<RouterDrawerController>.value(value: controller),
      ChangeNotifierProvider<IdentityClient>.value(value: identities),
      Provider<AppStorage>.value(value: storage),
      Provider<BaseCacheManager>.value(value: const NoImageCacheManager()),
      Provider<AnyRouteObserver>.value(value: env.routeObserver),
      ChangeNotifierProvider<VideoService>.value(value: env.videos),
    ],
    child: MaterialApp(
      home: Scaffold(
        appBar: AppBar(),
        drawer: const RouterDrawer(),
        body: const SizedBox(),
      ),
    ),
  );

  testWidgets('the other modes hide the category and Wiki entries', (
    tester,
  ) async {
    env.settings.drawerMode.value = DrawerMode.viewer;
    await tester.pumpWidget(wrapDrawerOnly());
    await tester.pumpAndSettle();
    await openDrawer(tester);

    for (final String name in [
      'News',
      'Music',
      'Videos',
      'Projects',
      'Games',
      'Community',
      'General',
      'Wiki',
    ]) {
      expect(find.text(name), findsNothing);
    }
  });

  testWidgets('tapping a category opens that filtered page, selected', (
    tester,
  ) async {
    env.settings.drawerMode.value = DrawerMode.feeds;
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();
    await openDrawer(tester);

    await tester.tap(find.text('News'));
    await tester.pumpAndSettle();

    // No subscriptions, so the page is the empty state — but it
    // is the /feeds/news route, not the plain /feeds one.
    expect(find.text('No feeds yet'), findsOneWidget);
    final Route? route = ModalRoute.of(
      tester.element(find.text('No feeds yet')),
    );
    expect(route?.settings.name, '/feeds/news');

    // Reopening the drawer shows News as the selected entry.
    await openDrawer(tester);
    final ListTile newsTile = tester.widget<ListTile>(
      find.ancestor(of: find.text('News'), matching: find.byType(ListTile)),
    );
    expect(newsTile.selected, isTrue);
  });

  testWidgets('the Wiki entry opens the search on the Wikis tab', (
    tester,
  ) async {
    env.settings.drawerMode.value = DrawerMode.feeds;
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();
    await openDrawer(tester);

    // The Wiki entry sits at the bottom of the drawer group,
    // below the fold at the test size — scroll it into view
    // before tapping (the ListView only builds visible rows).
    await tester.scrollUntilVisible(find.text('Wiki'), 200);
    await tester.tap(find.text('Wiki'));
    await tester.pumpAndSettle();

    expect(find.byType(FeedsSearchPage), findsOneWidget);
    final Route? route = ModalRoute.of(tester.element(find.byType(TabBar)));
    expect(route?.settings.name, '/feeds/wiki');
    final TabController tabController = DefaultTabController.of(
      tester.element(find.byType(TabBar)),
    );
    expect(tabController.index, 1);
  });
}
