import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _SamePage extends StatelessWidget {
  const _SamePage(this.label);
  final String label;
  @override
  Widget build(BuildContext context) =>
      Scaffold(body: Center(child: Text(label)));
}

void main() {
  testWidgets('§397 menu selection follows exact route, not page type', (
    tester,
  ) async {
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey();
    late RouterDrawerController controller;
    await tester.pumpWidget(
      NavigationProvider(
        destinations: [
          NamedRouterDrawerDestination(
            path: '/',
            name: 'Home',
            builder: (context) => const _SamePage('home'),
            unique: true,
          ),
          NamedRouterDrawerDestination(
            path: '/multimedia/new-submissions',
            name: 'New Submissions',
            builder: (context) => const _SamePage('new'),
            unique: true,
          ),
          NamedRouterDrawerDestination(
            path: '/multimedia/radio',
            name: 'Radio',
            builder: (context) => const _SamePage('radio'),
            unique: true,
          ),
        ],
        child: Builder(
          builder: (context) {
            controller = context.read<RouterDrawerController>();
            return MaterialApp(
              navigatorKey: navigatorKey,
              navigatorObservers: [DrawerSelectionObserver()],
              routes: controller.routes,
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(controller.drawerSelection, '/');

    navigatorKey.currentState!.pushNamed('/multimedia/new-submissions');
    await tester.pumpAndSettle();
    expect(controller.drawerSelection, '/multimedia/new-submissions');

    // Radio builds the same page type: exact route must win.
    resetNavigatorTo(navigatorKey.currentState!, '/multimedia/radio');
    await tester.pumpAndSettle();
    expect(find.text('radio'), findsOneWidget);
    expect(controller.drawerSelection, '/multimedia/radio');

    // Back to Home re-marks Home; an unnamed pushed page keeps
    // its section.
    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(controller.drawerSelection, '/');
    navigatorKey.currentState!.pushNamed('/multimedia/radio');
    await tester.pumpAndSettle();
    navigatorKey.currentState!.push(
      MaterialPageRoute<void>(builder: (context) => const _SamePage('detail')),
    );
    await tester.pumpAndSettle();
    expect(controller.drawerSelection, '/multimedia/radio');
  });
}
