import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/app/widget/workspace_tabs.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

/// §1131 (Okami 2026-12-28 11:11 CST, PC, tras cerrar
/// el expandido Hanimu): «no esta reaccionando en este
/// momento las pestañas, no me deja ni cerrar la
/// actual». A click must never start the tab drag
/// session (its release can be eaten by a native embed
/// view, stranding the pointer), closing the current
/// tab and + must react, and a deliberate drag holding
/// a beat still reorders.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Settings> pumpTabs(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final Settings settings = Settings(await SharedPreferences.getInstance());
    settings.drawerMode.value = DrawerMode.manga;
    settings.workspaceTabSpecs = const [
      WorkspaceTabSpec(mode: DrawerMode.viewer, identityId: 5),
      WorkspaceTabSpec(mode: DrawerMode.streaming, identityId: 7),
    ];
    settings.activeWorkspaceTab.value = 2;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        builder: (context, _) => MultiProvider(
          providers: [
            Provider<Settings>.value(value: settings),
            NavigationProvider(
              destinations: [
                NamedRouterDrawerDestination(
                  name: 'Home',
                  path: '/',
                  builder: (_) => const Scaffold(body: Text('tab home')),
                ),
              ],
            ),
          ],
          child: const WorkspaceTabsLayout(
            child: Scaffold(body: Text('primary app')),
          ),
        ),
        home: const Scaffold(body: Text('app navigator home')),
      ),
    );
    await tester.pumpAndSettle();
    return settings;
  }

  testWidgets('§1131 micro-click switches, close current and + react', (
    tester,
  ) async {
    final Settings settings = await pumpTabs(tester);
    // Micro-moving click on Gallery: switches, and no
    // drag session starts from the click.
    final TestGesture click = await tester.startGesture(
      tester.getCenter(find.text(DrawerMode.viewer.label)),
      kind: PointerDeviceKind.mouse,
    );
    await click.moveBy(const Offset(4, 2));
    await tester.pump();
    await click.up();
    await tester.pumpAndSettle();
    expect(settings.activeWorkspaceTab.value, 1);

    // Back to Streaming, then close the CURRENT tab.
    await tester.tap(find.text(DrawerMode.streaming.label));
    await tester.pumpAndSettle();
    expect(settings.activeWorkspaceTab.value, 2);
    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();
    expect(settings.workspaceTabSpecs.length, 1);
    expect(settings.workspaceTabSpecs.single.mode, DrawerMode.viewer);

    // + still creates and activates one new tab.
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    expect(settings.workspaceTabSpecs.length, 2);
    expect(settings.activeWorkspaceTab.value, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('§1131 deliberate drag holding a beat still reorders', (
    tester,
  ) async {
    final Settings settings = await pumpTabs(tester);
    final Offset from = tester.getCenter(find.text(DrawerMode.streaming.label));
    final Offset to = tester.getCenter(find.text(DrawerMode.viewer.label));
    final TestGesture gesture = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(clickDragDelay + const Duration(milliseconds: 50));
    await gesture.moveBy(const Offset(-24, 0));
    await tester.pump();
    await gesture.moveTo(to);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(settings.workspaceTabSpecs.first.mode, DrawerMode.streaming);
    expect(settings.workspaceTabSpecs.last.mode, DrawerMode.viewer);
    expect(tester.takeException(), isNull);
  });

  testWidgets('§1131 activator recovers from a stranded press', (tester) async {
    int runs = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: PointerClickActivator(
              onActivate: () => runs++,
              child: const SizedBox(width: 120, height: 48, child: Text('tab')),
            ),
          ),
        ),
      ),
    );
    final Offset center = tester.getCenter(find.text('tab'));
    // Press whose release never arrives (eaten by a
    // native embed view), then hover with no buttons:
    // the stranded press clears and the next real click
    // activates exactly once.
    final TestGesture stranded = await tester.startGesture(
      center,
      kind: PointerDeviceKind.mouse,
    );
    await stranded.moveBy(const Offset(2, 0));
    await tester.pump();
    await stranded.removePointer();
    await tester.pump();
    await tester.tap(find.text('tab'));
    await tester.pumpAndSettle();
    expect(runs, 1);
    expect(tester.takeException(), isNull);
  });
}
