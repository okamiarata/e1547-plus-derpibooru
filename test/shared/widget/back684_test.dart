import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// §684 (Okami 2026-12-18): in Streaming, the phone back
/// button closed the app instead of returning. A section
/// restored as the only initial route had nothing to pop.
/// Initial routes now keep Home beneath the section.
void main() {
  Map<String, WidgetBuilder> routes() => {
    '/': (context) => const Scaffold(body: Text('home')),
    '/multimedia/streaming': (context) => Scaffold(
      body: Column(
        children: [
          const Text('streaming'),
          Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const Scaffold(body: Text('stream detail')),
                ),
              ),
              child: const Text('open detail'),
            ),
          ),
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                builder: (_) => const Text('source menu'),
              ),
              child: const Text('open menu'),
            ),
          ),
        ],
      ),
    ),
  };

  Widget app(String initialRoute) => MaterialApp(
    initialRoute: initialRoute,
    routes: routes(),
    onGenerateInitialRoutes: (route) => initialRoutesWithHome(route, routes()),
  );

  testWidgets('back from a restored section returns Home '
      'instead of leaving the app', (tester) async {
    await tester.pumpWidget(app('/multimedia/streaming'));
    await tester.pumpAndSettle();
    expect(find.text('streaming'), findsOneWidget);

    final bool handled = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(handled, isTrue);
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('back from Home itself is not handled, so the '
      'app can still close from Home', (tester) async {
    await tester.pumpWidget(app('/'));
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);

    final bool handled = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(handled, isFalse);
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('detail and menu above the section pop first, '
      'then back returns Home', (tester) async {
    await tester.pumpWidget(app('/multimedia/streaming'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('open detail'));
    await tester.pumpAndSettle();
    expect(find.text('stream detail'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('streaming'), findsOneWidget);

    await tester.tap(find.text('open menu'));
    await tester.pumpAndSettle();
    expect(find.text('source menu'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('source menu'), findsNothing);
    expect(find.text('streaming'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('an unknown saved tab route still stacks Home '
      'beneath the unknown page', (tester) async {
    final GlobalKey<NavigatorState> tabNavigator = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Navigator(
          key: tabNavigator,
          initialRoute: '/gone',
          onGenerateInitialRoutes: (_, route) => initialRoutesWithHome(
            route,
            routes(),
            unknownBuilder: (_) =>
                const Scaffold(body: Text('Unknown section')),
          ),
          onGenerateRoute: (settings) => MaterialPageRoute<dynamic>(
            settings: settings,
            builder:
                routes()[settings.name] ??
                (_) => const Scaffold(body: Text('Unknown section')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Unknown section'), findsOneWidget);
    expect(tabNavigator.currentState!.canPop(), isTrue);

    await tabNavigator.currentState!.maybePop();
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
  });
}
