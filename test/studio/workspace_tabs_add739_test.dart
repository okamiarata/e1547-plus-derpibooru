import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/app/widget/workspace_tabs.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

/// §739: the tab bar "+" sometimes rendered as the §404
/// error surface (huge yellow "!"). The bar lives in
/// MaterialApp.builder, above the Navigator's Overlay, so
/// a Tooltip there has no Overlay ancestor and throws on
/// hover (desktop) / long-press. The add button must stay
/// a normal tappable "+" with any number of tabs.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Settings> settings() async {
    SharedPreferences.setMockInitialValues({});
    return Settings(await SharedPreferences.getInstance());
  }

  // Mirrors lib/app/widget/app.dart: WorkspaceTabsLayout in
  // MaterialApp.builder, wrapping the Navigator child, so
  // there is no Overlay ancestor above the tab bar.
  Widget app(Settings settings) {
    return MaterialApp(
      builder: (context, child) => MultiProvider(
        providers: [Provider<Settings>.value(value: settings)],
        child: NavigationProvider(
          destinations: [
            NamedRouterDrawerDestination(
              name: 'Home',
              path: '/',
              builder: (context) => const Scaffold(body: Text('tab home')),
            ),
          ],
          child: WorkspaceTabsLayout(child: child!),
        ),
      ),
      home: const Scaffold(body: Text('primary app')),
    );
  }

  testWidgets('§739 + survives hover and tap without an Overlay ancestor', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final Settings s = await settings();
    s.workspaceTabSpecs = const [
      WorkspaceTabSpec(mode: DrawerMode.viewer, identityId: 1),
    ];
    await tester.pumpWidget(app(s));
    await tester.pumpAndSettle();

    final Finder add = find.byIcon(Icons.add);
    expect(add, findsOneWidget);
    expect(tester.getSize(add), const Size(24, 24));

    // Desktop hover is what triggered the tooltip crash.
    final TestGesture mouse = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
    );
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(add));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.add), findsOneWidget);

    // Still tappable: adds and activates a new tab.
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(s.workspaceTabSpecs.length, 2);
    expect(s.activeWorkspaceTab.value, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('§739 + stays normal size with many tabs; close x tappable', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final Settings s = await settings();
    s.workspaceTabSpecs = [
      for (int i = 0; i < 12; i++)
        WorkspaceTabSpec(mode: DrawerMode.viewer, identityId: i),
    ];
    await tester.pumpWidget(app(s));
    await tester.pumpAndSettle();

    // Scroll the bar to the end: + is a normal 24dp icon in
    // a >=40dp tap target, not scaled by tab count/width.
    await tester.drag(
      find.ancestor(
        of: find.byIcon(Icons.close).first,
        matching: find.byType(SingleChildScrollView),
      ),
      const Offset(-2000, 0),
    );
    await tester.pumpAndSettle();
    final Finder add = find.byIcon(Icons.add);
    expect(add, findsOneWidget);
    expect(tester.getSize(add), const Size(24, 24));
    final Finder addButton = find.ancestor(
      of: add,
      matching: find.byType(InkWell),
    );
    expect(tester.getSize(addButton.first).height, greaterThanOrEqualTo(40));
    expect(tester.takeException(), isNull);

    // Close x on a tab chip keeps a usable tap target.
    final Finder close = find.byIcon(Icons.close).first;
    final Finder closeButton = find.ancestor(
      of: close,
      matching: find.byType(InkWell),
    );
    expect(tester.getSize(closeButton.first).width, greaterThanOrEqualTo(24));
    expect(tester.getSize(closeButton.first).height, greaterThanOrEqualTo(24));
  });
}
