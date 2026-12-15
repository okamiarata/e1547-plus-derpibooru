import 'package:e1547/shared/shared.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<GlobalKey<NavigatorState>> _pumpMenu(
  WidgetTester tester, {
  TargetPlatform platform = TargetPlatform.windows,
}) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  drawerCollapsedSwitch.value = true;
  drawerExpandedSwitch.value = false;
  addTearDown(() {
    drawerExpandedSwitch.value = false;
    drawerCollapsedSwitch.value = false;
  });
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(platform: platform),
      navigatorKey: navigatorKey,
      home: NavigationProvider(
        destinations: [
          NamedRouterDrawerDestination(
            name: 'Home',
            icon: const Icon(Icons.home),
            path: '/',
            builder: (_) => const Scaffold(body: Text('home page')),
          ),
          NamedRouterDrawerDestination(
            name: 'Search',
            icon: const Icon(Icons.search),
            path: '/search',
            builder: (_) => const Scaffold(body: Text('search page')),
          ),
        ],
        child: RouterDrawerMenuLayout(
          navigatorKey: navigatorKey,
          child: const Scaffold(body: Center(child: Text('content'))),
        ),
      ),
    ),
  );
  await tester.pump();
  return navigatorKey;
}

void main() {
  testWidgets('§392 desktop hover unrolls, leaving rolls back', (tester) async {
    await _pumpMenu(tester);
    expect(drawerExpandedSwitch.value, isFalse);
    final TestGesture mouse = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
    );
    await mouse.addPointer(location: const Offset(1000, 400));
    await mouse.moveTo(const Offset(40, 400));
    await tester.pump(
      RouterDrawerMenuLayout.hoverExpandDelay - const Duration(milliseconds: 1),
    );
    expect(drawerExpandedSwitch.value, isFalse);
    await tester.pump(const Duration(milliseconds: 2));
    expect(drawerExpandedSwitch.value, isTrue);
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Search'), findsOneWidget);

    await mouse.moveTo(const Offset(1000, 400));
    await tester.pump(
      RouterDrawerMenuLayout.hoverCollapseDelay -
          const Duration(milliseconds: 1),
    );
    expect(drawerExpandedSwitch.value, isTrue);
    // Re-entering during the grace period cancels rollback.
    await mouse.moveTo(const Offset(100, 400));
    await tester.pump(const Duration(milliseconds: 500));
    expect(drawerExpandedSwitch.value, isTrue);

    await mouse.moveTo(const Offset(1000, 400));
    await tester.pump(
      RouterDrawerMenuLayout.hoverCollapseDelay +
          const Duration(milliseconds: 2),
    );
    expect(drawerExpandedSwitch.value, isFalse);
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.takeException(), isNull);
  });

  testWidgets('§392 crossing the rail does not flash it open', (tester) async {
    await _pumpMenu(tester);
    final TestGesture mouse = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
    );
    await mouse.addPointer(location: const Offset(1000, 400));
    await mouse.moveTo(const Offset(40, 400));
    await tester.pump(const Duration(milliseconds: 50));
    await mouse.moveTo(const Offset(1000, 400));
    await tester.pump(const Duration(milliseconds: 500));
    expect(drawerExpandedSwitch.value, isFalse);
  });

  testWidgets('§392 hamburger click pins open against hover exit', (
    tester,
  ) async {
    await _pumpMenu(tester);
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pump(const Duration(milliseconds: 350));
    expect(drawerExpandedSwitch.value, isTrue);

    final TestGesture mouse = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
    );
    await mouse.addPointer(location: const Offset(100, 400));
    await mouse.moveTo(const Offset(1000, 400));
    await tester.pump(const Duration(milliseconds: 600));
    expect(drawerExpandedSwitch.value, isTrue);

    await tester.tap(find.byIcon(Icons.menu_open));
    await tester.pump(const Duration(milliseconds: 350));
    expect(drawerExpandedSwitch.value, isFalse);
  });

  testWidgets('§392 mobile has no hover expansion, click still works', (
    tester,
  ) async {
    await _pumpMenu(tester, platform: TargetPlatform.android);
    final TestGesture mouse = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
    );
    await mouse.addPointer(location: const Offset(1000, 400));
    await mouse.moveTo(const Offset(40, 400));
    await tester.pump(const Duration(milliseconds: 600));
    expect(drawerExpandedSwitch.value, isFalse);

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pump(const Duration(milliseconds: 350));
    expect(drawerExpandedSwitch.value, isTrue);
  });
}
