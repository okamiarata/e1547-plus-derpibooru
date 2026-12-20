import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/app/widget/workspace_tabs.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('§832 detach only on unaccepted drag well below bar', () {
    expect(workspaceTabDragDetaches(endDy: 300, wasAccepted: false), isTrue);
    expect(workspaceTabDragDetaches(endDy: 300, wasAccepted: true), isFalse);
    expect(workspaceTabDragDetaches(endDy: 40, wasAccepted: false), isFalse);
  });

  testWidgets('§832 plain drag reorders tabs and drop inside splits', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final Settings settings = Settings(await SharedPreferences.getInstance());
    settings.workspaceTabSpecs = const [
      WorkspaceTabSpec(mode: DrawerMode.feeds, identityId: 5),
      WorkspaceTabSpec(mode: DrawerMode.creator, identityId: 7),
    ];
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
                  builder: (_) => const Scaffold(body: Text('tab home')),
                ),
              ],
            ),
          ],
          child: const WorkspaceTabsLayout(
            child: Scaffold(body: Text('primary app')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Plain drag (no long press): Creator tab onto Feeds tab.
    final Offset from = tester.getCenter(find.text(DrawerMode.creator.label));
    final Offset to = tester.getCenter(find.text(DrawerMode.feeds.label));
    final TestGesture gesture = await tester.startGesture(from);
    await gesture.moveBy(const Offset(-20, 0));
    await tester.pump();
    await gesture.moveTo(to);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(settings.workspaceTabSpecs.first.mode, DrawerMode.creator);
    expect(settings.workspaceTabSpecs.last.mode, DrawerMode.feeds);

    // Drag a tab into the content: split view activates.
    final Offset tab = tester.getCenter(find.text(DrawerMode.feeds.label));
    final TestGesture split = await tester.startGesture(tab);
    await split.moveBy(const Offset(0, 30));
    await tester.pump();
    await split.moveTo(const Offset(700, 500));
    await tester.pump();
    expect(find.text('Drop to open in split view'), findsOneWidget);
    await split.up();
    await tester.pumpAndSettle();
    expect(settings.splitViewEnabled.value, isTrue);
    expect(settings.splitViewMode.value, DrawerMode.feeds);
    expect(tester.takeException(), isNull);
  });
}
