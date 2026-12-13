import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/follow/follow.dart';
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
  late Identity testerIdentity;
  late Identity yerfIdentity;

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
    testerIdentity = await identities.add(
      IdentityRequest(host: env.fake.url, username: 'tester'),
    );
    await identities.activate(testerIdentity.id);
    // A guest Yerf identity, for the Artists entry gating: the
    // entry shows only while the active identity is Yerf.
    yerfIdentity = await identities.add(
      const IdentityRequest(host: 'https://yerf.metafur.org'),
    );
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
    // One tile (56) per scroll: a larger step jumps the offset
    // past an entry without ever building it — the viewport
    // only builds its visible range, and the ensureVisible
    // jumps before it advance the position without a frame
    // in between, so a 200 step can skip a whole entry.
    for (final String name in [
      'NSFW Feeds',
      'News',
      'Music',
      'Videos',
      'Projects',
      'Games',
      'Community',
      'General',
      'Wiki',
      'Feed Favorites',
      'Feed History',
    ]) {
      await tester.scrollUntilVisible(find.text(name), 56);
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
      'Fanfics',
      'Feed Favorites',
      'Feed History',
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
    await tester.scrollUntilVisible(find.text('Wiki'), 56);
    await tester.ensureVisible(find.text('Wiki'));
    await tester.pumpAndSettle();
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

  testWidgets('the Feed Favorites entry opens the favorites page', (
    tester,
  ) async {
    env.settings.drawerMode.value = DrawerMode.feeds;
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();
    await openDrawer(tester);

    await tester.scrollUntilVisible(find.text('Feed Favorites'), 200);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Feed Favorites'));
    await tester.pumpAndSettle();

    expect(find.byType(FeedFavoritesPage), findsOneWidget);
    final Route? route = ModalRoute.of(
      tester.element(find.byType(FeedFavoritesPage)),
    );
    expect(route?.settings.name, '/feeds/favorites');
  });

  testWidgets('the Feed History entry opens the history page', (tester) async {
    env.settings.drawerMode.value = DrawerMode.feeds;
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();
    await openDrawer(tester);

    await tester.scrollUntilVisible(find.text('Feed History'), 200);
    // scrollUntilVisible only starts the scroll animation
    // (ensureVisible); settle before tapping, or the tap
    // lands where the entry was, not where it ends up.
    await tester.pumpAndSettle();
    await tester.tap(find.text('Feed History'));
    await tester.pumpAndSettle();

    expect(find.byType(FeedHistoryPage), findsOneWidget);
    final Route? route = ModalRoute.of(
      tester.element(find.byType(FeedHistoryPage)),
    );
    expect(route?.settings.name, '/feeds/history');
  });

  testWidgets('Journal / Notes is global: visible in every mode', (
    tester,
  ) async {
    for (final DrawerMode mode in [
      DrawerMode.viewer,
      DrawerMode.creator,
      DrawerMode.characters,
      DrawerMode.feeds,
    ]) {
      env.settings.drawerMode.value = mode;
      await tester.pumpWidget(wrapDrawerOnly());
      await tester.pumpAndSettle();
      await openDrawer(tester);

      await tester.scrollUntilVisible(find.text('Journal / Notes'), 200);
      expect(find.text('Journal / Notes'), findsOneWidget);
      // The drawer stays open between pumps; rebuild closed by
      // pumping a fresh widget next round.
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    }
  });

  testWidgets('Lore / Wiki shows in characters mode only', (tester) async {
    env.settings.drawerMode.value = DrawerMode.viewer;
    await tester.pumpWidget(wrapDrawerOnly());
    await tester.pumpAndSettle();
    await openDrawer(tester);
    expect(find.text('Lore / Wiki'), findsNothing);

    // The drawer stays open across pumpWidget (the Scaffold
    // state is reused when the widget types match), so the
    // next openDrawer tap would land on a drawer entry and
    // close it. Pump a fresh widget first, as the
    // 'Journal / Notes is global' test does.
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    env.settings.drawerMode.value = DrawerMode.characters;
    await tester.pumpWidget(wrapDrawerOnly());
    await tester.pumpAndSettle();
    await openDrawer(tester);
    await tester.scrollUntilVisible(find.text('Lore / Wiki'), 200);
    await tester.pumpAndSettle();
    expect(find.text('Lore / Wiki'), findsOneWidget);
  });

  testWidgets('the Lore / Wiki entry opens the lore page', (tester) async {
    env.settings.drawerMode.value = DrawerMode.characters;
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();
    await openDrawer(tester);

    await tester.scrollUntilVisible(find.text('Lore / Wiki'), 200);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lore / Wiki'));
    await tester.pumpAndSettle();

    expect(find.byType(LoreWikiPage), findsOneWidget);
    final Route? route = ModalRoute.of(
      tester.element(find.byType(LoreWikiPage)),
    );
    expect(route?.settings.name, '/lore');
  });

  testWidgets('a Yerf identity shows the Artists entry in viewer mode', (
    tester,
  ) async {
    // Real async (drift's watch stream) inside the FakeAsync
    // test zone never emits: run it in the real-async zone,
    // the route_test.dart pattern.
    await tester.runAsync(() => identities.activate(yerfIdentity.id));
    env.settings.drawerMode.value = DrawerMode.viewer;
    await tester.pumpWidget(wrapDrawerOnly());
    await tester.pumpAndSettle();
    await openDrawer(tester);

    await tester.scrollUntilVisible(find.text('Artists'), 200);
    await tester.pumpAndSettle();
    expect(find.text('Artists'), findsOneWidget);
  });

  testWidgets('a non-Yerf identity hides the Artists entry', (tester) async {
    await tester.runAsync(() => identities.activate(testerIdentity.id));
    env.settings.drawerMode.value = DrawerMode.viewer;
    await tester.pumpWidget(wrapDrawerOnly());
    await tester.pumpAndSettle();
    await openDrawer(tester);

    expect(find.text('Artists'), findsNothing);
  });

  testWidgets('task 12: New Submissions and Timeline in Gallery and Feeds', (
    tester,
  ) async {
    // Feeds: New Submissions (all sources) with the Timeline
    // (text stream) below it.
    env.settings.drawerMode.value = DrawerMode.feeds;
    await tester.pumpWidget(wrapDrawerOnly());
    await tester.pumpAndSettle();
    await openDrawer(tester);

    await tester.scrollUntilVisible(find.text('New Submissions'), 200);
    expect(find.text('New Submissions'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Timeline'), 200);
    expect(find.text('Timeline'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Timeline')).dy,
      greaterThan(tester.getTopLeft(find.text('New Submissions')).dy),
    );

    // Gallery: Timeline (followed) plus New Submissions of
    // the active source only.
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    env.settings.drawerMode.value = DrawerMode.viewer;
    await tester.pumpWidget(wrapDrawerOnly());
    await tester.pumpAndSettle();
    await openDrawer(tester);

    await tester.scrollUntilVisible(find.text('Timeline'), 200);
    expect(find.text('Timeline'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('New Submissions'), 200);
    expect(find.text('New Submissions'), findsOneWidget);

    // Characters: its own Timeline entry.
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    env.settings.drawerMode.value = DrawerMode.characters;
    await tester.pumpWidget(wrapDrawerOnly());
    await tester.pumpAndSettle();
    await openDrawer(tester);

    await tester.scrollUntilVisible(find.text('Timeline'), 200);
    expect(find.text('Timeline'), findsOneWidget);
    expect(find.text('New Submissions'), findsNothing);
  });

  testWidgets('the Timeline entry opens the creator timeline in creator mode', (
    tester,
  ) async {
    env.settings.drawerMode.value = DrawerMode.creator;
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();
    await openDrawer(tester);

    await tester.scrollUntilVisible(find.text('Timeline'), 200);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Timeline'));
    await tester.pumpAndSettle();

    expect(find.byType(CreatorTimelinePage), findsOneWidget);
    expect(find.byType(FollowsTimelinePage), findsNothing);
    final Route? route = ModalRoute.of(
      tester.element(find.byType(CreatorTimelinePage)),
    );
    expect(route?.settings.name, '/timeline');
  });

  test('Materials sits below Submit, above the general block (§155)', () {
    final List<String?> paths = [
      for (final destination in rootDestintations) destination.path,
    ];
    expect(paths.indexOf('/materials'), paths.indexOf('/upload') + 1);
    expect(paths.indexOf('/materials'), lessThan(paths.indexOf('/history')));
  });

  testWidgets('FANBOX sits below New Comics and opens its section', (
    tester,
  ) async {
    // Drawer order (§234): New Submissions and New Comics
    // first, then the timelines, then Gallery Favourites,
    // then FANBOX; Gallery likewise New Submissions, New
    // Comics, then Timeline.
    final List<String?> paths = [
      for (final destination in rootDestintations) destination.path,
    ];
    expect(
      paths.indexOf('/feeds/new-comics'),
      paths.indexOf('/new-submissions') + 1,
    );
    expect(
      paths.indexOf('/feeds/timeline'),
      paths.indexOf('/feeds/new-comics') + 1,
    );
    expect(
      paths.indexOf('/feeds/comics-timeline'),
      paths.indexOf('/feeds/timeline') + 1,
    );
    expect(
      paths.indexOf('/feeds/gallery-favourites'),
      paths.indexOf('/feeds/comics-timeline') + 1,
    );
    expect(
      paths.indexOf('/feeds/fanbox'),
      paths.indexOf('/feeds/gallery-favourites') + 1,
    );
    expect(
      paths.indexOf('/gallery/new-comics'),
      paths.indexOf('/gallery/new-submissions') + 1,
    );
    expect(
      paths.indexOf('/timeline'),
      paths.indexOf('/gallery/new-comics') + 1,
    );

    env.settings.drawerMode.value = DrawerMode.feeds;
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();
    await openDrawer(tester);

    await tester.scrollUntilVisible(find.text('FANBOX'), 200);
    await tester.pumpAndSettle();
    await tester.tap(find.text('FANBOX'));
    await tester.pumpAndSettle();

    // Its own section: FANBOX title, per-profile empty
    // state, and the add-creator field (URL/@creator/id).
    final Route? route = ModalRoute.of(
      tester.element(find.text('No FANBOX creators yet')),
    );
    expect(route?.settings.name, '/feeds/fanbox');
    await tester.tap(find.text('Add a FANBOX creator'));
    await tester.pumpAndSettle();
    expect(find.text('Creator URL, @creator or creatorId'), findsOneWidget);
  });

  testWidgets('the New Submissions entry opens the page', (tester) async {
    env.settings.drawerMode.value = DrawerMode.feeds;
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();
    await openDrawer(tester);

    await tester.scrollUntilVisible(find.text('New Submissions'), 200);
    await tester.pumpAndSettle();
    await tester.tap(find.text('New Submissions'));
    await tester.pumpAndSettle();

    expect(find.byType(NewSubmissionsPage), findsOneWidget);
    final Route? route = ModalRoute.of(
      tester.element(find.byType(NewSubmissionsPage)),
    );
    expect(route?.settings.name, '/new-submissions');
  });
}
