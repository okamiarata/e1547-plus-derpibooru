import 'package:e1547/pool/pool.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

void main() {
  setUpAll(initializeTestApp);

  late TestEnvironment env;

  setUp(() async {
    env = await TestEnvironment.start();
  });

  tearDown(() => env.dispose());

  displayTest('§450 My Pools beside Pools/Galleries under the header, '
      'never in the status bar', (tester) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 32);
    addTearDown(tester.view.reset);
    await tester.runAsync(() => tester.pumpWidget(env.app(const PoolsPage())));
    await env.settle(tester, animating: true);

    final Finder tabSwitch = find.byType(PoolsTabSwitch);
    expect(tabSwitch, findsOneWidget);
    expect(find.text('My Pools'), findsOneWidget);
    // Under the header: below the status bar AND below
    // the app bar, not above it.
    final double switchTop = tester.getTopLeft(tabSwitch).dy;
    final double appBarBottom = tester.getBottomLeft(find.byType(AppBar)).dy;
    expect(switchTop, greaterThanOrEqualTo(32));
    expect(switchTop, greaterThanOrEqualTo(appBarBottom));

    // My Pools opens in place, switch still under header.
    await tester.tap(find.text('My Pools'));
    await env.settle(tester, animating: true);
    expect(find.byType(PoolsTabSwitch), findsOneWidget);
    expect(
      tester.getTopLeft(find.byType(PoolsTabSwitch)).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.byType(AppBar)).dy),
    );

    // Back to Pools.
    await tester.tap(
      find.descendant(
        of: find.byType(PoolsTabSwitch),
        matching: find.text('Pools'),
      ),
    );
    await env.settle(tester, animating: true);
    expect(find.byType(PoolsTabSwitch), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
