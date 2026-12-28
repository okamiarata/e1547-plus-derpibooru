import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/app/widget/workspace_tabs.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

/// §949 (Okami 2026-12-24 04:16 CST, PC): «Ya no
/// reaccionan las pestañas, si las toco no pasa nada».
/// Tabs Manga/Series x2 + Streaming, AniPM Guest.
/// A real mouse click micro-moves; the tab Draggable
/// (§832 plain drag) must not swallow the click, an
/// expanded/stuck playback overlay in the content must
/// not block the tab bar, and split siblings keep
/// working.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Settings> pumpTabs(
    WidgetTester tester, {
    Widget child = const Scaffold(body: Text('primary app')),
  }) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final Settings settings = Settings(await SharedPreferences.getInstance());
    settings.drawerMode.value = DrawerMode.manga;
    settings.workspaceTabSpecs = const [
      WorkspaceTabSpec(mode: DrawerMode.manga, identityId: 5),
      WorkspaceTabSpec(mode: DrawerMode.streaming, identityId: 7),
    ];
    settings.activeWorkspaceTab.value = 2;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        // §949: mirror lib/app/widget/app.dart — the tab
        // layout sits in MaterialApp.builder ABOVE the app
        // Navigator, so it has no Navigator ancestor; the
        // old test put it in home, where showMenu found
        // MaterialApp's Navigator and masked the bug.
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
          child: WorkspaceTabsLayout(child: child),
        ),
        home: const Scaffold(body: Text('app navigator home')),
      ),
    );
    await tester.pumpAndSettle();
    return settings;
  }

  testWidgets('§949 click with micro-movement still activates tab', (
    tester,
  ) async {
    final Settings settings = await pumpTabs(tester);
    final Offset center = tester.getCenter(
      find.text(DrawerMode.manga.label).first,
    );
    final TestGesture gesture = await tester.startGesture(
      center,
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(3, 2));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(settings.activeWorkspaceTab.value, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('§949 content overlay never blocks the tab bar', (tester) async {
    final Settings settings = await pumpTabs(
      tester,
      child: const Scaffold(
        body: Stack(
          children: [
            Positioned.fill(
              child: ColoredBox(color: Colors.black, child: SizedBox.expand()),
            ),
            Center(child: Text('expanded playback')),
          ],
        ),
      ),
    );
    await tester.tap(find.text(DrawerMode.manga.label).last);
    await tester.pumpAndSettle();
    expect(settings.activeWorkspaceTab.value, 1);
    await tester.tap(find.text(DrawerMode.streaming.label));
    await tester.pumpAndSettle();
    expect(settings.activeWorkspaceTab.value, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('§949 + micro-click creates one tab, right-click menu opens', (
    tester,
  ) async {
    final Settings settings = await pumpTabs(tester);
    final int before = settings.workspaceTabSpecs.length;
    final TestGesture plus = await tester.startGesture(
      tester.getCenter(find.byIcon(Icons.add)),
      kind: PointerDeviceKind.mouse,
    );
    await plus.moveBy(const Offset(3, 1));
    await tester.pump();
    await plus.up();
    await tester.pumpAndSettle();
    expect(settings.workspaceTabSpecs.length, before + 1);
    expect(settings.activeWorkspaceTab.value, before + 1);

    // §851 right-click menu: no Navigator ancestor in
    // the real shell — it must open, not throw.
    // §1080: the new tab page also shows a Streaming
    // mode tile; the chip is the first match.
    await tester.tap(
      find.text(DrawerMode.streaming.label).first,
      buttons: kSecondaryButton,
    );
    await tester.pumpAndSettle();
    expect(find.text('Duplicate tab'), findsOneWidget);
    expect(find.text('Close tab'), findsOneWidget);
    await tester.tap(find.text('Duplicate tab'));
    await tester.pumpAndSettle();
    expect(settings.workspaceTabSpecs.length, before + 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('§949 variant sheet pick survives micro-movement', (
    tester,
  ) async {
    DrawerMode? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                picked = await showDrawerVariantChooser(context, const [
                  DrawerMode.viewer,
                  DrawerMode.manga,
                ], current: DrawerMode.viewer);
              },
              child: const Text('choose'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('choose'));
    await tester.pumpAndSettle();
    expect(find.text(DrawerMode.manga.label), findsOneWidget);
    final TestGesture gesture = await tester.startGesture(
      tester.getCenter(find.text(DrawerMode.manga.label)),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(2, 3));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(picked, DrawerMode.manga);
    expect(tester.takeException(), isNull);
  });

  test('§949 activator guard: one click, one run', () {
    final ClickActivationGuard guard = ClickActivationGuard();
    expect(guard.tryRun(), isTrue);
    expect(guard.tryRun(), isFalse);
  });

  testWidgets('§949 plain drag still reorders, close still closes', (
    tester,
  ) async {
    final Settings settings = await pumpTabs(tester);
    final Offset from = tester.getCenter(find.text(DrawerMode.streaming.label));
    final Offset to = tester.getCenter(find.text(DrawerMode.manga.label).last);
    final TestGesture gesture = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    // §1131: the drag starts after holding a beat, so
    // a click can never start (and strand) the session.
    await tester.pump(clickDragDelay + const Duration(milliseconds: 50));
    await gesture.moveBy(const Offset(-24, 0));
    await tester.pump();
    await gesture.moveTo(to);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(settings.workspaceTabSpecs.first.mode, DrawerMode.streaming);
    expect(settings.workspaceTabSpecs.last.mode, DrawerMode.manga);

    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();
    expect(settings.workspaceTabSpecs.length, 1);
    expect(tester.takeException(), isNull);
  });
}
