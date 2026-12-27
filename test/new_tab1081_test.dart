import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/app/widget/new_tab.dart';
import 'package:e1547/app/widget/workspace_tabs.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

/// §1081 (Okami 2026-12-26 12:08 CST): «Esta ventana
/// no se podra usar en telefono, solo en tablet y pc,
/// osea solo en plataformas donde esta habilitado el
/// sistema de pestañas y ventanas». The §1080 new tab
/// page inherits the tabs/windows gate: width alone
/// let a wide phone in landscape in.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('§1081 gate matrix: phone out, tablet/PC in', () {
    bool gate(Size size, {bool desktop = false, double? width}) =>
        tabsWindowsEnabled(
          width: width ?? size.width,
          screenSize: size,
          isDesktop: desktop,
        );
    // Phone, however wide its landscape is.
    expect(gate(const Size(412, 915)), isFalse);
    expect(gate(const Size(1200, 400)), isFalse);
    // Tablet: landscape in, portrait below the
    // breakpoint stays out until rotated.
    expect(gate(const Size(1280, 800)), isTrue);
    expect(gate(const Size(800, 1280)), isFalse);
    // PC: wide in at any window height, narrow out.
    expect(gate(const Size(1400, 500), desktop: true), isTrue);
    expect(gate(const Size(900, 800), desktop: true), isFalse);
    // Available width below the breakpoint (a panel)
    // keeps the system off even on a tablet screen.
    expect(gate(const Size(1280, 800), width: 700), isFalse);
  });

  Future<Settings> pumpApp(
    WidgetTester tester, {
    required Size size,
    required TargetPlatform platform,
    bool tabsLayout = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final Settings settings = Settings(await SharedPreferences.getInstance());
    settings.drawerMode.value = DrawerMode.viewer;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: platform),
        builder: (context, child) => MultiProvider(
          providers: [
            Provider<Settings>.value(value: settings),
            NavigationProvider(
              destinations: [
                NamedRouterDrawerDestination(
                  name: 'Home',
                  path: '/',
                  builder: (_) => const Scaffold(body: Text('tab home')),
                ),
                NamedRouterDrawerDestination(
                  name: 'New tab',
                  path: newTabRoute,
                  icon: const Icon(Icons.tab_outlined),
                  group: 'new-tab',
                  visible: (_) => false,
                  builder: (_) => const NewTabPage(),
                ),
              ],
            ),
          ],
          child: tabsLayout
              ? const WorkspaceTabsLayout(
                  child: Scaffold(body: Text('primary app')),
                )
              : child!,
        ),
        routes: {
          '/': (_) => const Scaffold(body: Text('home page')),
          newTabRoute: (_) => const NewTabPage(),
        },
        initialRoute: tabsLayout ? '/' : newTabRoute,
      ),
    );
    await tester.pumpAndSettle();
    return settings;
  }

  testWidgets('§1081 wide phone landscape: no tab bar, specs kept', (
    tester,
  ) async {
    final Settings settings = await pumpApp(
      tester,
      size: const Size(1200, 400),
      platform: TargetPlatform.android,
    );
    settings.workspaceTabSpecs = const [
      WorkspaceTabSpec(mode: DrawerMode.viewer, route: newTabRoute),
    ];
    settings.activeWorkspaceTab.value = 1;
    await tester.pumpAndSettle();

    expect(find.text('primary app'), findsOneWidget);
    expect(find.byIcon(Icons.add), findsNothing);
    expect(find.byKey(const ValueKey('new-tab-search-field')), findsNothing);
    // Saved tabs are not deleted on the phone; they
    // come back on tablet/PC.
    expect(settings.workspaceTabSpecs.single.isNewTab, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('§1081 tablet landscape: + opens the new tab page', (
    tester,
  ) async {
    await pumpApp(
      tester,
      size: const Size(1280, 800),
      platform: TargetPlatform.android,
    );
    expect(find.byIcon(Icons.add), findsOneWidget);
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('new-tab-search-field')), findsOneWidget);
    expect(find.byKey(const ValueKey('new-tab-unavailable')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('§1081 narrow PC window: no tab bar until widened', (
    tester,
  ) async {
    await pumpApp(
      tester,
      size: const Size(900, 800),
      platform: TargetPlatform.linux,
    );
    expect(find.text('primary app'), findsOneWidget);
    expect(find.byIcon(Icons.add), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('§1081 phone reaching the route is refused, Home works', (
    tester,
  ) async {
    await pumpApp(
      tester,
      size: const Size(1200, 400),
      platform: TargetPlatform.android,
      tabsLayout: false,
    );
    expect(find.byKey(const ValueKey('new-tab-unavailable')), findsOneWidget);
    expect(find.byKey(const ValueKey('new-tab-search-field')), findsNothing);
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(find.text('home page'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('§1081 tablet portrait reaching the route is refused', (
    tester,
  ) async {
    await pumpApp(
      tester,
      size: const Size(800, 1280),
      platform: TargetPlatform.android,
      tabsLayout: false,
    );
    expect(find.byKey(const ValueKey('new-tab-unavailable')), findsOneWidget);
    expect(find.byKey(const ValueKey('new-tab-search-field')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
