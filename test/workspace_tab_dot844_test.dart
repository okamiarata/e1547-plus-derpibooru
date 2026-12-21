import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/app/widget/workspace_tabs.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    '§844 dot marks only the active tab, even with duplicate labels',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final Settings settings = Settings(await SharedPreferences.getInstance());
      // Okami's screenshot: Gallery + two Manga / Series tabs.
      settings.drawerMode.value = DrawerMode.viewer;
      settings.workspaceTabSpecs = const [
        WorkspaceTabSpec(mode: DrawerMode.manga, identityId: 5),
        WorkspaceTabSpec(mode: DrawerMode.manga, identityId: 7),
      ];
      settings.activeWorkspaceTab.value = 2;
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

      Finder dot(int index) =>
          find.byKey(ValueKey('workspace-tab-active-dot-$index'));

      // Only the second Manga tab carries the dot.
      expect(dot(0), findsNothing);
      expect(dot(1), findsNothing);
      expect(dot(2), findsOneWidget);
      final Container dotWidget = tester.widget<Container>(dot(2));
      expect(tester.getSize(dot(2)), const Size(8, 8));
      expect(
        (dotWidget.decoration! as BoxDecoration).color,
        ThemeData(platform: TargetPlatform.linux).colorScheme.primary,
      );
      // Reserved slot: labels do not move when active changes.
      final double galleryX = tester.getTopLeft(find.text('Gallery')).dx;
      final double mangaX = tester
          .getTopLeft(find.text('Manga / Series').first)
          .dx;

      // Tap the first Manga tab: the dot moves there alone.
      await tester.tap(find.text('Manga / Series').first);
      await tester.pumpAndSettle();
      expect(settings.activeWorkspaceTab.value, 1);
      expect(dot(0), findsNothing);
      expect(dot(1), findsOneWidget);
      expect(dot(2), findsNothing);
      expect(tester.getTopLeft(find.text('Gallery')).dx, galleryX);
      expect(tester.getTopLeft(find.text('Manga / Series').first).dx, mangaX);

      // Tap the primary Gallery tab: dot on the primary.
      await tester.tap(find.text('Gallery'));
      await tester.pumpAndSettle();
      expect(settings.activeWorkspaceTab.value, 0);
      expect(dot(0), findsOneWidget);
      expect(dot(1), findsNothing);
      expect(dot(2), findsNothing);

      // §844 split icon: absent while split is off, on
      // the primary tab alone while it is active — even
      // when another tab is the active one — and gone
      // again when split closes.
      final Finder splitIcon = find.byKey(
        const ValueKey('workspace-tab-split-icon'),
      );
      expect(splitIcon, findsNothing);
      settings.splitViewEnabled.value = true;
      await tester.pumpAndSettle();
      expect(splitIcon, findsOneWidget);
      expect(tester.widget<Icon>(splitIcon).icon, Icons.view_column);
      // It sits on the primary chip: right of the Gallery
      // label, left of the first Manga tab.
      expect(
        tester.getCenter(splitIcon).dx,
        greaterThan(tester.getCenter(find.text('Gallery')).dx),
      );
      expect(
        tester.getCenter(splitIcon).dx,
        lessThan(tester.getCenter(find.text('Manga / Series').first).dx),
      );
      await tester.tap(find.text('Manga / Series').last);
      await tester.pumpAndSettle();
      expect(settings.activeWorkspaceTab.value, 2);
      expect(dot(2), findsOneWidget);
      expect(splitIcon, findsOneWidget);
      settings.splitViewEnabled.value = false;
      await tester.pumpAndSettle();
      expect(splitIcon, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
