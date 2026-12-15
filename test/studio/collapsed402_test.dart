import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('§402 collapsed content fills beside rail, no black strips', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Size? logical;
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            const SizedBox(width: 48),
            Expanded(
              child: CollapsedContentScale(
                screenSize: const Size(390, 800),
                railWidth: 48,
                menuWidth: 48,
                expansion: 0,
                child: Builder(
                  builder: (context) {
                    logical = MediaQuery.sizeOf(context);
                    return Scaffold(
                      appBar: AppBar(title: const Text('Fiction Home')),
                      body: GridView.count(
                        crossAxisCount: 2,
                        children: const [
                          Card(key: Key('card-a')),
                          Card(key: Key('card-b')),
                        ],
                      ),
                      floatingActionButton: FloatingActionButton(
                        onPressed: () {},
                        child: const Icon(Icons.add),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pump();

    // Same normal logical layout as non-collapsed.
    expect(logical!.width, closeTo(390, 0.01));
    expect(logical!.height, greaterThan(800));

    // Painted scaffold fills exactly the space beside
    // the rail: no black strip at the end or bottom.
    final Rect scaffold = tester.getRect(find.byType(Scaffold));
    expect(scaffold.left, closeTo(48, 0.5));
    expect(scaffold.right, closeTo(390, 0.5));
    expect(scaffold.top, closeTo(0, 0.5));
    expect(scaffold.bottom, closeTo(800, 0.5));

    // Grid cards reach the painted end edge.
    final Rect cardB = tester.getRect(find.byKey(const Key('card-b')));
    expect(cardB.right, closeTo(390, 1));

    // FAB sits at the physical bottom-end corner
    // (16dp margin, scaled), not floating above a strip.
    final Rect fab = tester.getRect(find.byType(FloatingActionButton));
    expect(fab.right, closeTo(390 - 16 * 342 / 390, 1));
    expect(fab.bottom, closeTo(800 - 16 * 342 / 390, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('§402 opening menu overlays, never pushes content', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 800);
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
            child: const Scaffold(
              key: Key('content'),
              body: Center(child: Text('content')),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final Rect before = tester.getRect(find.byKey(const Key('content')));
    expect(before.left, closeTo(48, 0.5));
    expect(before.right, closeTo(390, 0.5));
    expect(before.bottom, closeTo(800, 0.5));

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    expect(drawerExpandedSwitch.value, isTrue);
    expect(find.byIcon(Icons.menu_open), findsOneWidget);
    // Menu unrolled above the content; content rect is
    // exactly what it was beside the rail.
    final Rect after = tester.getRect(find.byKey(const Key('content')));
    expect(after, before);
    expect(tester.takeException(), isNull);
  });
}
