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

/// §605 (Okami, Linux desktop): split button, horizontal
/// toggle and close all errored (yellow !), mode icons
/// would not drag. Real shell shape: collapsed menu
/// OUTSIDE the Navigator (picker sheet had no Navigator),
/// Fiction primary, width >= 1024.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    drawerCollapsedSwitch.value = false;
    drawerExpandedSwitch.value = false;
    splitModeDragActive.value = false;
  });

  testWidgets('§605 split controls in collapsed-menu shell', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'drawerMode': 'characters'});
    final Settings settings = Settings(await SharedPreferences.getInstance());
    final AppDatabase sqlite = AppDatabase(NativeDatabase.memory());
    addTearDown(sqlite.close);
    final IdentityClient identities = IdentityClient(database: sqlite);
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
    drawerCollapsedSwitch.value = true;
    drawerExpandedSwitch.value = true;
    final destinations = [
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
        theme: ThemeData(platform: TargetPlatform.linux),
        home: MultiProvider(
          providers: [
            Provider<Settings>.value(value: settings),
            ChangeNotifierProvider<IdentityClient>.value(value: identities),
            ChangeNotifierProvider<TraitsClient>.value(
              value: TraitsClient(database: sqlite),
            ),
            NavigationProvider(
              destinations: destinations,
              drawerHeader: (_) => const DrawerModeSwitcher(),
            ),
          ],
          child: SplitViewLayout(
            child: RouterDrawerMenuLayout(
              navigatorKey: navigatorKey,
              child: Navigator(
                key: navigatorKey,
                initialRoute: '/',
                onGenerateRoute: (routeSettings) => MaterialPageRoute<dynamic>(
                  settings: routeSettings,
                  builder: destinations.first.builder,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('primary panel'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Split button beside Collapse opens picker (no
    // Navigator error from the shell menu context).
    await tester.tap(find.byKey(const ValueKey('split-view-button')));
    await tester.pumpAndSettle();
    expect(find.text('Same mode, another source'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Pick another mode: second panel opens.
    await tester.tap(find.text('Open in second panel').first);
    await tester.pumpAndSettle();
    expect(settings.splitViewEnabled.value, isTrue);
    expect(find.text('second panel'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Horizontal toggle, then back to vertical.
    await tester.tap(find.byTooltip('Horizontal split (stacked)'));
    await tester.pumpAndSettle();
    expect(settings.splitViewOrientation.value, 'horizontal');
    expect(find.text('second panel'), findsOneWidget);
    await tester.tap(find.byTooltip('Vertical split (side by side)'));
    await tester.pumpAndSettle();
    expect(settings.splitViewOrientation.value, 'vertical');
    expect(tester.takeException(), isNull);

    // Divider drag changes ratio.
    final double before = settings.splitViewRatio.value;
    await tester.drag(
      find.byKey(const ValueKey('split-view-divider')),
      const Offset(120, 0),
    );
    await tester.pumpAndSettle();
    expect(settings.splitViewRatio.value, greaterThan(before));

    // Close split.
    await tester.tap(find.byTooltip('Close split view'));
    await tester.pumpAndSettle();
    expect(settings.splitViewEnabled.value, isFalse);
    expect(find.text('second panel'), findsNothing);
    expect(tester.takeException(), isNull);

    // Drag a header mode icon out onto content opens
    // split with that mode; menu was unrolled.
    drawerExpandedSwitch.value = true;
    await tester.pumpAndSettle();
    final Finder creatorIcon = find.byIcon(Icons.brush_outlined).first;
    await tester.drag(creatorIcon, const Offset(800, 200));
    await tester.pumpAndSettle();
    expect(settings.splitViewEnabled.value, isTrue);
    expect(settings.splitViewMode.value, DrawerMode.creator);
    expect(settings.drawerMode.value, DrawerMode.characters);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 5));
  });
  testWidgets('§605 split button valid at narrow desktop width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final Settings settings = Settings(await SharedPreferences.getInstance());
    final AppDatabase sqlite = AppDatabase(NativeDatabase.memory());
    addTearDown(sqlite.close);
    final GlobalKey<ScaffoldState> scaffoldKey = GlobalKey<ScaffoldState>();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<Settings>.value(value: settings),
          ChangeNotifierProvider<IdentityClient>.value(
            value: IdentityClient(database: sqlite),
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
          theme: ThemeData(platform: TargetPlatform.linux),
          home: Scaffold(
            key: scaffoldKey,
            drawer: const RouterDrawer(),
            body: const Text('body'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    scaffoldKey.currentState!.openDrawer();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('split-view-button')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('split-view-button')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('engages at window width 1024'), findsOneWidget);
    await tester.tap(find.text('Open in second panel').first);
    await tester.pumpAndSettle();
    expect(settings.splitViewEnabled.value, isTrue);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 5));
  });
}
