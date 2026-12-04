import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// Art events in the Tasks calendar: event days carry a marker
/// and selecting one lists the events below the day's dues;
/// months without events show nothing extra.
void main() {
  late TestEnvironment env;
  late AppStorage storage;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
  });

  tearDownAll(() async {
    await env.dispose();
  });

  Future<void> pumpTasks(WidgetTester tester) async {
    // A tall viewport: the page is a lazily-built ListView, so
    // the "Due <day>" section below the calendar is only built
    // when it is on screen.
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      env.app(
        const StudioTasksPage(),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester, animating: true);
  }

  /// Moves the calendar from the current month to [year]/[month]
  /// with the header chevrons.
  Future<void> goToMonth(WidgetTester tester, int year, int month) async {
    final DateTime now = DateTime.now();
    final int delta = (year - now.year) * 12 + (month - now.month);
    final String tooltip = delta < 0 ? 'Previous month' : 'Next month';
    for (int i = 0; i < delta.abs(); i++) {
      await tester.tap(find.byTooltip(tooltip));
      await tester.pump();
    }
  }

  testWidgets('October 15 lists Inktober and Kinktober', (tester) async {
    await pumpTasks(tester);
    await goToMonth(tester, 2026, 10);
    expect(find.text('October 2026'), findsOneWidget);

    await tester.tap(find.text('15'));
    await tester.pump();

    expect(find.text('Art events'), findsOneWidget);
    expect(find.text('Inktober'), findsOneWidget);
    expect(find.text('Kinktober'), findsOneWidget);
  });

  testWidgets('a December day has no art events section', (tester) async {
    await pumpTasks(tester);
    await goToMonth(tester, 2026, 12);
    expect(find.text('December 2026'), findsOneWidget);

    await tester.tap(find.text('25'));
    await tester.pump();

    expect(find.text('Art events'), findsNothing);
    expect(find.text('Nothing due this day.'), findsOneWidget);
  });
}
