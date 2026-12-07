import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget app(GlobalKey<NavigatorState> navigator) => MaterialApp(
    navigatorKey: navigator,
    routes: {
      '/': (context) => const Scaffold(body: Text('home')),
      '/profile': (context) =>
          const Scaffold(appBar: _CloseAppBar(), body: Text('profile')),
    },
  );

  testWidgets('resetNavigatorTo keeps Home beneath the section, so '
      'back and the close button return there instead of leaving '
      'the app', (tester) async {
    final GlobalKey<NavigatorState> navigator = GlobalKey();
    await tester.pumpWidget(app(navigator));
    await tester.pumpAndSettle();

    resetNavigatorTo(navigator.currentState!, '/profile');
    await tester.pumpAndSettle();
    expect(find.text('profile'), findsOneWidget);
    expect(navigator.currentState!.canPop(), isTrue);

    // The X on the (failed) profile page pops back Home.
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
    expect(navigator.currentState!.canPop(), isFalse);
  });

  testWidgets('PageCloseButton on the only route goes Home instead '
      'of doing nothing', (tester) async {
    final GlobalKey<NavigatorState> navigator = GlobalKey();
    await tester.pumpWidget(app(navigator));
    await tester.pumpAndSettle();

    // Profile as the sole route, the old drawer-reset shape.
    navigator.currentState!.pushNamedAndRemoveUntil('/profile', (_) => false);
    await tester.pumpAndSettle();
    expect(navigator.currentState!.canPop(), isFalse);

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('a section reset above Home still owns the drawer '
      'selection', (tester) async {
    final GlobalKey<NavigatorState> navigator = GlobalKey();
    late RouterDrawerController controller;
    await tester.pumpWidget(
      NavigationProvider(
        destinations: [
          NamedRouterDrawerDestination(
            path: '/',
            name: 'Home',
            unique: true,
            builder: (context) => const _HomePage(),
          ),
          NamedRouterDrawerDestination(
            path: '/favorites',
            name: 'Favorites',
            unique: true,
            builder: (context) => const _FavPage(),
          ),
        ],
        builder: (context, child) {
          controller = context.read<RouterDrawerController>();
          return MaterialApp(
            navigatorKey: navigator,
            routes: controller.routes,
          );
        },
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(controller.drawerSelection, '/');

    resetNavigatorTo(navigator.currentState!, '/favorites');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('fav page'), findsOneWidget);
    expect(controller.drawerSelection, '/favorites');
  });

  testWidgets('resetNavigatorTo to Home leaves a single route', (tester) async {
    final GlobalKey<NavigatorState> navigator = GlobalKey();
    await tester.pumpWidget(app(navigator));
    await tester.pumpAndSettle();

    resetNavigatorTo(navigator.currentState!, '/profile');
    await tester.pumpAndSettle();
    resetNavigatorTo(navigator.currentState!, '/');
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
    expect(navigator.currentState!.canPop(), isFalse);
  });
}

class _CloseAppBar extends StatelessWidget implements PreferredSizeWidget {
  const _CloseAppBar();

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) =>
      AppBar(leading: const PageCloseButton());
}

class _HomePage extends StatelessWidget {
  const _HomePage();

  @override
  Widget build(BuildContext context) =>
      const RouterDrawerEntry<_HomePage>(child: Text('home page'));
}

class _FavPage extends StatelessWidget {
  const _FavPage();

  @override
  Widget build(BuildContext context) =>
      const RouterDrawerEntry<_FavPage>(child: Text('fav page'));
}
