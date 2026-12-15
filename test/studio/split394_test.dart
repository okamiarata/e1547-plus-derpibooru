import 'package:drift/native.dart';
import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/app/data/storage.dart';
import 'package:e1547/app/widget/split_view.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:e1547/user/widget/drawer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 150)),
  );
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('§394 same mode in both split panels', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      'splitViewEnabled': true,
      'drawerMode': 'viewer',
      'splitViewMode': 'viewer',
    });
    final Settings settings = Settings(await SharedPreferences.getInstance());
    expect(settings.effectiveSplitViewMode, DrawerMode.viewer);
    final List<RouterDrawerDestination> destinations = [
      NamedRouterDrawerDestination(
        name: 'Home',
        path: '/',
        builder: (context) => Scaffold(
          body: Text(
            DrawerModeScope.maybeOf(context)?.isSecondaryPanel ?? false
                ? 'second panel'
                : 'primary panel',
          ),
        ),
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: MultiProvider(
          providers: [
            Provider<Settings>.value(value: settings),
            NavigationProvider(destinations: destinations),
          ],
          child: SplitViewLayout(
            child: Navigator(
              initialRoute: '/',
              onGenerateRoute: (routeSettings) => MaterialPageRoute<dynamic>(
                settings: routeSettings,
                builder: destinations.first.builder,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('primary panel'), findsOneWidget);
    expect(find.text('second panel'), findsOneWidget);
    // Header mode menu includes the primary mode too.
    await tester.tap(find.byTooltip('Second panel mode'));
    await tester.pumpAndSettle();
    expect(find.text('Gallery'), findsWidgets);
    expect(find.text('Creator'), findsWidgets);
  });

  testWidgets('§394 split button beside Collapse menu picks another '
      'mode or same mode on another source', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final AppDatabase sqlite = AppDatabase(NativeDatabase.memory());
    addTearDown(sqlite.close);
    final IdentityClient identities = IdentityClient(database: sqlite);
    late final Identity first;
    late final Identity second;
    await tester.runAsync(() async {
      first = await identities.add(
        const IdentityRequest(host: 'https://e926.net', username: 'first'),
      );
      second = await identities.add(
        const IdentityRequest(
          host: 'https://derpibooru.org',
          username: 'second',
        ),
      );
      await identities.activate(first.id);
    });
    final Settings settings = Settings(await SharedPreferences.getInstance());
    settings.identity.value = first.id;
    settings.drawerMode.value = DrawerMode.viewer;
    final GlobalKey<ScaffoldState> scaffoldKey = GlobalKey<ScaffoldState>();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<Settings>.value(value: settings),
          ChangeNotifierProvider<IdentityClient>.value(value: identities),
          ChangeNotifierProvider<TraitsClient>.value(
            value: TraitsClient(database: sqlite),
          ),
          NavigationProvider(
            destinations: [
              NamedRouterDrawerDestination(
                name: 'Home',
                path: '/',
                builder: (_) => const Scaffold(body: Text('home')),
              ),
            ],
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            key: scaffoldKey,
            appBar: AppBar(title: const Text('home')),
            drawer: const RouterDrawer(),
            body: const Text('body'),
          ),
        ),
      ),
    );
    await settle(tester);

    // Split button sits beside Collapse menu, same row.
    scaffoldKey.currentState!.openDrawer();
    await settle(tester);
    final Offset collapse = tester.getCenter(find.text('Collapse menu'));
    final Offset split = tester.getCenter(
      find.byKey(const ValueKey('split-view-button')),
    );
    expect(split.dx, greaterThan(collapse.dx));
    expect((split.dy - collapse.dy).abs(), lessThan(30));

    // Another mode.
    await tester.tap(find.byKey(const ValueKey('split-view-button')));
    await settle(tester);
    expect(find.text('Same mode, another source'), findsOneWidget);
    await tester.tap(find.text('Creator').last);
    await settle(tester);
    expect(settings.splitViewEnabled.value, isTrue);
    expect(settings.splitViewMode.value, DrawerMode.creator);
    expect(settings.splitViewIdentity.value, 0);

    // Same mode, another source.
    scaffoldKey.currentState!.openDrawer();
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('split-view-button')));
    await settle(tester);
    await tester.tap(find.text('Gallery').last);
    await settle(tester);
    expect(find.text('Source for second panel'), findsOneWidget);
    expect(find.text('Current source'), findsOneWidget);
    await tester.tap(find.text('second'));
    await settle(tester);
    expect(settings.splitViewEnabled.value, isTrue);
    expect(settings.splitViewMode.value, DrawerMode.viewer);
    expect(settings.splitViewIdentity.value, second.id);
    expect(settings.identity.value, first.id);
    // Flush avatar/cache timers before teardown.
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('§394 desktop dragging a mode icon out of the menu '
      'activates split with that mode', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'drawerMode': 'viewer'});
    final Settings settings = Settings(await SharedPreferences.getInstance());
    final GlobalKey<ScaffoldState> scaffoldKey = GlobalKey<ScaffoldState>();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        home: MultiProvider(
          providers: [
            Provider<Settings>.value(value: settings),
            NavigationProvider(
              destinations: [
                NamedRouterDrawerDestination(
                  name: 'Home',
                  path: '/',
                  builder: (_) => const Scaffold(body: Text('home')),
                ),
              ],
            ),
          ],
          child: Scaffold(
            key: scaffoldKey,
            drawer: const Drawer(child: DrawerModeSwitcher()),
            body: const Text('content'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    scaffoldKey.currentState!.openDrawer();
    await tester.pumpAndSettle();
    expect(settings.splitViewEnabled.value, isFalse);
    await tester.drag(find.byIcon(Icons.brush_outlined), const Offset(760, 0));
    await tester.pumpAndSettle();
    expect(settings.splitViewEnabled.value, isTrue);
    expect(settings.splitViewMode.value, DrawerMode.creator);
    expect(settings.drawerMode.value, DrawerMode.viewer);
  });
}
