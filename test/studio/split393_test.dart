import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/app/widget/split_view.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

Widget _page(BuildContext context, String name) {
  final DrawerModeScope? scope = DrawerModeScope.maybeOf(context);
  final String panel = scope?.isSecondaryPanel ?? false ? 'second' : 'primary';
  return Scaffold(
    body: Column(
      children: [
        Text('${scope?.mode.label} $name $panel'),
        if (name == 'home')
          TextButton(
            key: ValueKey('open-detail-$panel'),
            onPressed: () => Navigator.of(context).pushNamed('/detail'),
            child: const Text('Open detail'),
          ),
      ],
    ),
  );
}

Future<Settings> _pump(
  WidgetTester tester, {
  Size size = const Size(1280, 800),
  Map<String, Object> values = const {},
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({
    'splitViewEnabled': true,
    'drawerMode': 'viewer',
    'splitViewMode': 'creator',
    ...values,
  });
  final Settings settings = Settings(await SharedPreferences.getInstance());
  final List<RouterDrawerDestination> destinations = [
    NamedRouterDrawerDestination(
      name: 'Home',
      path: '/',
      builder: (context) => _page(context, 'home'),
    ),
    NamedRouterDrawerDestination(
      name: 'Detail',
      path: '/detail',
      builder: (context) => _page(context, 'detail'),
    ),
  ];
  await tester.pumpWidget(
    MaterialApp(
      home: MultiProvider(
        providers: [
          Provider<Settings>.value(value: settings),
          NavigationProvider(destinations: destinations),
        ],
        child: SplitViewLayout(
          child: Navigator(
            initialRoute: '/',
            onGenerateRoute: (routeSettings) => MaterialPageRoute<dynamic>(
              settings: routeSettings,
              builder: destinations
                  .firstWhere((d) => d.path == routeSettings.name)
                  .builder,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return settings;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('§393 breakpoint and ratio clamp', () {
    expect(SplitViewLayout.isWide(1023), isFalse);
    expect(SplitViewLayout.isWide(1024), isTrue);
    expect(SplitViewLayout.clampRatio(0.1), 0.3);
    expect(SplitViewLayout.clampRatio(0.9), 0.7);
  });

  testWidgets('§393 vertical split: two modes, independent '
      'navigation, draggable divider, close', (tester) async {
    final Settings settings = await _pump(tester);
    expect(find.text('Gallery home primary'), findsOneWidget);
    expect(find.text('Creator home second'), findsOneWidget);
    expect(find.byKey(const ValueKey('split-view-divider')), findsOneWidget);

    // Secondary navigation does not touch the primary panel.
    await tester.tap(find.byKey(const ValueKey('open-detail-second')));
    await tester.pumpAndSettle();
    expect(find.text('Creator detail second'), findsOneWidget);
    expect(find.text('Gallery home primary'), findsOneWidget);

    await tester.drag(
      find.byKey(const ValueKey('split-view-divider')),
      const Offset(120, 0),
    );
    await tester.pumpAndSettle();
    expect(settings.splitViewRatio.value, greaterThan(0.55));

    await tester.tap(find.byTooltip('Close split view'));
    await tester.pumpAndSettle();
    expect(settings.splitViewEnabled.value, isFalse);
    expect(find.text('Creator detail second'), findsNothing);
    expect(find.text('Gallery home primary'), findsOneWidget);
  });

  testWidgets('§393 horizontal split stacks panels and '
      'divider drags vertically', (tester) async {
    final Settings settings = await _pump(
      tester,
      values: const {'splitViewOrientation': 'horizontal'},
    );
    expect(settings.splitViewHorizontal, isTrue);
    final Offset primary = tester.getTopLeft(find.text('Gallery home primary'));
    final Offset secondary = tester.getTopLeft(
      find.text('Creator home second'),
    );
    expect(secondary.dy, greaterThan(primary.dy + 200));

    await tester.drag(
      find.byKey(const ValueKey('split-view-divider')),
      const Offset(0, 100),
    );
    await tester.pumpAndSettle();
    expect(settings.splitViewRatio.value, greaterThan(0.55));

    // Header toggles back to vertical.
    await tester.tap(find.byTooltip('Vertical split (side by side)'));
    await tester.pumpAndSettle();
    expect(settings.splitViewHorizontal, isFalse);
  });

  testWidgets('§393 secondary mode switch keeps primary mode', (tester) async {
    final Settings settings = await _pump(tester);
    await tester.tap(find.byTooltip('Second panel mode'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fiction').last);
    await tester.pumpAndSettle();
    expect(settings.splitViewMode.value, DrawerMode.characters);
    expect(settings.drawerMode.value, DrawerMode.viewer);
    expect(find.text('Fiction home second'), findsOneWidget);
    expect(find.text('Gallery home primary'), findsOneWidget);
  });

  testWidgets('§393 narrow width keeps single panel', (tester) async {
    await _pump(tester, size: const Size(800, 1000));
    expect(find.text('Gallery home primary'), findsOneWidget);
    expect(find.text('Creator home second'), findsNothing);
    expect(find.byKey(const ValueKey('split-view-divider')), findsNothing);
  });
}
