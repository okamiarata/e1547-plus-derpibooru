import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/app/widget/workspace_tabs.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

/// §740: on desktop the collapsed menu did not show in an
/// extra workspace tab — only the app-bar hamburger. Extra
/// tabs are full-screen panels like the primary tab, so the
/// collapsed rail must render there too (persisted
/// preference), with exactly one hamburger. Expanded
/// preference keeps the normal overlay drawer.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Settings> settings({required bool collapsed}) async {
    SharedPreferences.setMockInitialValues({});
    final Settings s = Settings(await SharedPreferences.getInstance());
    s.drawerCollapsed.value = collapsed;
    s.workspaceTabSpecs = const [
      WorkspaceTabSpec(mode: DrawerMode.viewer, identityId: 1),
    ];
    s.activeWorkspaceTab.value = 1;
    return s;
  }

  Widget app(Settings s) {
    return MaterialApp(
      theme: ThemeData(platform: TargetPlatform.windows),
      builder: (context, child) => MultiProvider(
        providers: [Provider<Settings>.value(value: s)],
        child: NavigationProvider(
          destinations: [
            NamedRouterDrawerDestination(
              name: 'Home',
              icon: const Icon(Icons.home),
              path: '/',
              builder: (context) => Scaffold(
                appBar: const DefaultAppBar(title: Text('tab home')),
                drawer: routerDrawerFor(context),
                body: const Text('tab content'),
              ),
            ),
            NamedRouterDrawerDestination(
              name: 'Search',
              icon: const Icon(Icons.search),
              path: '/search',
              builder: (context) => Scaffold(
                appBar: const DefaultAppBar(title: Text('search')),
                drawer: routerDrawerFor(context),
                body: const Text('search content'),
              ),
            ),
          ],
          child: WorkspaceTabsLayout(
            child: RouterDrawerMenuLayout(
              navigatorKey: GlobalKey<NavigatorState>(),
              child: child!,
            ),
          ),
        ),
      ),
      home: Scaffold(
        appBar: const DefaultAppBar(title: Text('primary')),
        body: const Text('primary app'),
      ),
    );
  }

  testWidgets('§740 collapsed preference: rail in extra tab, one hamburger', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() {
      drawerCollapsedSwitch.value = false;
      drawerExpandedSwitch.value = false;
    });
    await tester.pumpWidget(app(await settings(collapsed: true)));
    await tester.pumpAndSettle();

    expect(find.text('tab content'), findsOneWidget);
    // Rail destinations beside the content.
    expect(find.byIcon(Icons.home), findsWidgets);
    expect(find.byIcon(Icons.search), findsOneWidget);
    // Exactly one visible hamburger: the rail's.
    expect(find.byIcon(Icons.menu), findsOneWidget);
    // Content is offset by the desktop rail width (80).
    expect(tester.getTopLeft(find.text('tab content')).dx, greaterThanOrEqualTo(80));
    expect(tester.takeException(), isNull);
  });

  testWidgets('§740 expanded preference: no rail, hamburger drawer works', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() {
      drawerCollapsedSwitch.value = false;
      drawerExpandedSwitch.value = false;
    });
    await tester.pumpWidget(app(await settings(collapsed: false)));
    await tester.pumpAndSettle();

    expect(find.text('tab content'), findsOneWidget);
    expect(find.byIcon(Icons.menu), findsOneWidget);
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    expect(find.text('Search'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
