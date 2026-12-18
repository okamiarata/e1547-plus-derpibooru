import 'package:e1547/app/widget/workspace_tabs.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

/// §675: tablet workspace tab bar sat under the status /
/// notification bar (edge-to-edge, no top inset).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Settings> settings() async {
    SharedPreferences.setMockInitialValues({});
    return Settings(await SharedPreferences.getInstance());
  }

  Widget app(Settings settings, void Function(MediaQueryData) probe) {
    return MaterialApp(
      home: MultiProvider(
        providers: [Provider<Settings>.value(value: settings)],
        child: WorkspaceTabsLayout(
          child: Builder(
            builder: (context) {
              probe(MediaQuery.of(context));
              return Scaffold(
                appBar: AppBar(title: const Text('section title')),
                body: const Text('primary app'),
              );
            },
          ),
        ),
      ),
    );
  }

  testWidgets('§675 wide tablet: tabs below status bar, inset consumed once', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 32);
    tester.view.viewPadding = const FakeViewPadding(top: 32);
    addTearDown(tester.view.reset);
    MediaQueryData? seen;
    await tester.pumpWidget(app(await settings(), (m) => seen = m));
    await tester.pumpAndSettle();

    // Tab chip label starts below the 32dp status bar.
    final Finder tabLabel = find.text('Gallery');
    expect(tabLabel, findsOneWidget);
    expect(tester.getTopLeft(tabLabel).dy, greaterThanOrEqualTo(32));
    // Content AppBar sits right below the 40dp tab bar:
    // status inset applied once, not again inside.
    final double titleTop = tester.getTopLeft(find.text('section title')).dy;
    expect(titleTop, greaterThanOrEqualTo(72));
    expect(titleTop, lessThan(72 + kToolbarHeight));
    expect(seen?.padding.top, 0);
    expect(seen?.viewPadding.top, 0);
  });

  testWidgets('§675 narrow phone: no tab bar, inset untouched', (tester) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 32);
    tester.view.viewPadding = const FakeViewPadding(top: 32);
    addTearDown(tester.view.reset);
    MediaQueryData? seen;
    await tester.pumpWidget(app(await settings(), (m) => seen = m));
    await tester.pumpAndSettle();

    expect(find.text('Gallery'), findsNothing);
    expect(
      tester.getTopLeft(find.text('section title')).dy,
      greaterThanOrEqualTo(32),
    );
    expect(seen?.padding.top, 32);
    expect(seen?.viewPadding.top, 32);
  });

  testWidgets('§675 wide desktop zero inset: tab bar at top as before', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(await settings(), (_) {}));
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(find.text('Gallery')).dy, lessThan(40));
    expect(
      tester.getTopLeft(find.text('section title')).dy,
      lessThan(40 + kToolbarHeight),
    );
  });
}
