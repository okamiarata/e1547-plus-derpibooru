import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/widget/drawer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

void main() {
  // §713 (Okami 2026-12-19): from the UNROLLED menu the
  // Gallery/Manga-Series (and Multimedia/Streaming)
  // variant sheet showed but its options did nothing;
  // only the collapsed rail worked. The shell menu sits
  // above the Navigator and covered the sheet. The
  // switcher now rolls the menu before opening the
  // sheet and applies the pick from captured refs.
  testWidgets('expanded switcher rolls menu and applies variant pick', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final Settings settings = Settings(await SharedPreferences.getInstance());
    final RouterDrawerController controller = RouterDrawerController(
      destinations: const [],
    );
    drawerExpandedSwitch.value = true;
    addTearDown(() => drawerExpandedSwitch.value = false);
    await tester.pumpWidget(
      Provider<Settings>.value(
        value: settings,
        child: ChangeNotifierProvider<RouterDrawerController>.value(
          value: controller,
          child: const MaterialApp(home: Scaffold(body: DrawerModeSwitcher())),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byTooltip('Gallery / Manga / Series'));
    await tester.pumpAndSettle();

    // Menu rolled back so the sheet is uncovered.
    expect(drawerExpandedSwitch.value, isFalse);
    expect(find.text('Manga / Series'), findsWidgets);

    await tester.tap(find.text('Manga / Series').last);
    await tester.pumpAndSettle();

    expect(settings.drawerMode.value, DrawerMode.manga);
  });

  testWidgets('expanded switcher applies Multimedia/Streaming pick', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final Settings settings = Settings(await SharedPreferences.getInstance());
    final RouterDrawerController controller = RouterDrawerController(
      destinations: const [],
    );
    drawerExpandedSwitch.value = true;
    addTearDown(() => drawerExpandedSwitch.value = false);
    await tester.pumpWidget(
      Provider<Settings>.value(
        value: settings,
        child: ChangeNotifierProvider<RouterDrawerController>.value(
          value: controller,
          child: const MaterialApp(home: Scaffold(body: DrawerModeSwitcher())),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byTooltip('Multimedia / Streaming'));
    await tester.pumpAndSettle();
    expect(drawerExpandedSwitch.value, isFalse);

    await tester.tap(find.text('Streaming').last);
    await tester.pumpAndSettle();

    expect(settings.drawerMode.value, DrawerMode.streaming);
  });
}
