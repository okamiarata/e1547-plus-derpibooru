import 'package:drift/native.dart';
import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/app/data/storage.dart';
import 'package:e1547/app/widget/split_view.dart';
import 'package:e1547/app/widget/workspace_tabs.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:e1547/user/widget/drawer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('§614 swap panels and move split to new tab', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      'drawerMode': 'characters',
      'splitViewEnabled': true,
      'splitViewMode': 'creator',
      'splitViewRatio': 0.4,
    });
    final Settings settings = Settings(await SharedPreferences.getInstance());
    final AppDatabase sqlite = AppDatabase(NativeDatabase.memory());
    addTearDown(sqlite.close);
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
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
            ChangeNotifierProvider<IdentityClient>.value(
              value: IdentityClient(database: sqlite),
            ),
            ChangeNotifierProvider<TraitsClient>.value(
              value: TraitsClient(database: sqlite),
            ),
            NavigationProvider(
              destinations: destinations,
              drawerHeader: (_) => const DrawerModeSwitcher(),
            ),
          ],
          child: WorkspaceTabsLayout(
            child: SplitViewLayout(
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
    expect(find.text('second panel'), findsOneWidget);
    final double primaryX = tester.getTopLeft(find.text('primary panel')).dx;
    final double secondX = tester.getTopLeft(find.text('second panel')).dx;
    expect(primaryX, lessThan(secondX));

    // Swap: order inverts, modes/ratio preserved.
    await tester.tap(find.byKey(const ValueKey('split-swap-button')));
    await tester.pumpAndSettle();
    expect(settings.splitViewSwapped.value, isTrue);
    expect(settings.splitViewRatio.value, 0.4);
    expect(settings.drawerMode.value, DrawerMode.characters);
    expect(settings.splitViewMode.value, DrawerMode.creator);
    expect(
      tester.getTopLeft(find.text('second panel')).dx,
      lessThan(tester.getTopLeft(find.text('primary panel')).dx),
    );
    expect(tester.takeException(), isNull);

    // Move split to a new tab: one tab, split closed, no dup.
    await tester.tap(find.byKey(const ValueKey('split-move-to-tab-button')));
    await tester.pumpAndSettle();
    expect(settings.splitViewEnabled.value, isFalse);
    expect(settings.workspaceTabSpecs.length, 1);
    expect(settings.workspaceTabSpecs.single.mode, DrawerMode.creator);
    expect(settings.activeWorkspaceTab.value, 1);
    expect(find.text('second panel'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 5));
  });
}
