import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// §424: collapsed mode, the Search destination in the
/// rail and the Search FAB at the content's bottom-end
/// corner did not activate (Okami, phone). The FAB sits
/// in the scaled content's end/bottom strip.
void main() {
  Widget wrap(GlobalKey<NavigatorState> navigatorKey, VoidCallback onFab) {
    final List<NamedRouterDrawerDestination> destinations = [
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
    ];
    return NavigationProvider(
      destinations: destinations,
      child: MaterialApp(
        navigatorKey: navigatorKey,
        routes: {
          '/': (_) => Scaffold(
            body: const Center(child: Text('content')),
            floatingActionButton: FloatingActionButton(
              key: const Key('search-fab'),
              onPressed: onFab,
              child: const Icon(Icons.add),
            ),
          ),
          '/search': destinations[1].builder,
        },
        builder: (context, child) =>
            RouterDrawerMenuLayout(navigatorKey: navigatorKey, child: child!),
      ),
    );
  }

  void collapsed(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    drawerCollapsedSwitch.value = true;
    drawerExpandedSwitch.value = false;
    addTearDown(() {
      drawerExpandedSwitch.value = false;
      drawerCollapsedSwitch.value = false;
    });
  }

  testWidgets('§424 bottom-end FAB activates in collapsed mode', (
    tester,
  ) async {
    collapsed(tester);
    int taps = 0;
    await tester.pumpWidget(wrap(GlobalKey<NavigatorState>(), () => taps++));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('search-fab')));
    await tester.pump();

    expect(taps, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('§424 rail Search destination opens Search', (tester) async {
    collapsed(tester);
    await tester.pumpWidget(wrap(GlobalKey<NavigatorState>(), () {}));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.search));
    await tester.pumpAndSettle();

    expect(find.text('search page'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
