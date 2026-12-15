import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

void main() {
  late Settings settings;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    settings = await Settings.getInstance();
  });

  Widget scoped(Widget child) => Provider<Settings>.value(
    value: settings,
    child: HandednessScope(
      child: MaterialApp(
        builder: (context, child) => HandednessDirectionality(child: child!),
        home: child,
      ),
    ),
  );

  Future<double> fabLeft(WidgetTester tester) async {
    await tester.pumpWidget(
      scoped(
        AdaptiveScaffold(
          body: const SizedBox.expand(),
          floatingActionButton: FloatingActionButton(
            onPressed: () {},
            child: const Icon(Icons.add),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return tester.getTopLeft(find.byType(FloatingActionButton)).dx;
  }

  testWidgets('the fab floats at the end for right handed use', (tester) async {
    final double screenWidth =
        tester.view.physicalSize.width / tester.view.devicePixelRatio;
    expect(await fabLeft(tester), greaterThan(screenWidth / 2));
  });

  testWidgets('§375 fab floats left in mirrored left-hand layout', (
    tester,
  ) async {
    settings.handedness.value = Handedness.left;
    final double screenWidth =
        tester.view.physicalSize.width / tester.view.devicePixelRatio;
    expect(await fabLeft(tester), lessThan(screenWidth / 2));
  });

  testWidgets('§375 left hand mirrors appbar/drawer, text readable', (
    tester,
  ) async {
    settings.handedness.value = Handedness.left;
    await tester.pumpWidget(
      scoped(
        Scaffold(
          appBar: AppBar(
            leading: const Icon(Icons.menu, key: Key('leading')),
            title: const Text('Readable title'),
            actions: const [Icon(Icons.search, key: Key('action'))],
          ),
          drawer: const Drawer(child: Text('Drawer text')),
          body: const Text('Body text', key: Key('body')),
          floatingActionButton: FloatingActionButton(
            onPressed: () {},
            child: const Icon(Icons.add),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final double width =
        tester.view.physicalSize.width / tester.view.devicePixelRatio;
    // App bar mirrored: leading right, action left.
    expect(
      tester.getCenter(find.byKey(const Key('leading'))).dx,
      greaterThan(width / 2),
    );
    expect(
      tester.getCenter(find.byKey(const Key('action'))).dx,
      lessThan(width / 2),
    );
    // FAB mirrored to the left thumb side.
    expect(
      tester.getTopLeft(find.byType(FloatingActionButton)).dx,
      lessThan(width / 2),
    );
    // Layout direction is RTL but glyphs are not flipped:
    // no Transform wraps the text and data is untouched.
    expect(
      Directionality.of(tester.element(find.byKey(const Key('body')))),
      TextDirection.rtl,
    );
    expect(
      find.ancestor(
        of: find.text('Body text'),
        matching: find.byType(Transform),
      ),
      findsNothing,
    );
    // Drawer opens from the right side.
    tester.state<ScaffoldState>(find.byType(Scaffold)).openDrawer();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byType(Drawer)).dx, greaterThan(0));
    expect(find.text('Drawer text'), findsOneWidget);
  });
}
