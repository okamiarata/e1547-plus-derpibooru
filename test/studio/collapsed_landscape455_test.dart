import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// §455: landscape phone, side cutout inset >= rail width:
/// the collapsed menu vanished (SafeArea ate the rail) and
/// only a sliver of the profile thumbnail showed.
void main() {
  testWidgets('§455 rail stays visible beside a side cutout', (tester) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1;
    tester.view.viewPadding = const FakeViewPadding(left: 90);
    tester.view.padding = const FakeViewPadding(left: 90);
    addTearDown(tester.view.reset);
    drawerCollapsedSwitch.value = true;
    drawerExpandedSwitch.value = false;
    addTearDown(() {
      drawerExpandedSwitch.value = false;
      drawerCollapsedSwitch.value = false;
    });
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
    final List<NamedRouterDrawerDestination> destinations = [
      NamedRouterDrawerDestination(
        name: 'Home',
        icon: const Icon(Icons.home),
        path: '/',
        builder: (_) => const Scaffold(body: Text('home page')),
      ),
    ];
    await tester.pumpWidget(
      NavigationProvider(
        destinations: destinations,
        child: MaterialApp(
          navigatorKey: navigatorKey,
          routes: {'/': (_) => const Scaffold(body: Text('content'))},
          builder: (context, child) =>
              RouterDrawerMenuLayout(navigatorKey: navigatorKey, child: child!),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final Finder menu = find.byIcon(Icons.menu);
    expect(menu, findsOneWidget);
    final Rect rect = tester.getRect(menu);
    // Fully right of the 90dp cutout, inside the screen.
    expect(rect.left, greaterThanOrEqualTo(90));
    expect(rect.right, lessThanOrEqualTo(800));
    expect(rect.width, greaterThan(0));
    await tester.tap(menu);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.menu_open), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
