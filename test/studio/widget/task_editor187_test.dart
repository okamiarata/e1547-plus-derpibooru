import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// §187: task/event editor — hover image, linked elements,
/// attached files and Add to calendar.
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

  testWidgets('editor shows hover, link, attach and calendar', (tester) async {
    tester.view.physicalSize = const Size(800, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      env.app(
        const StudioTaskEditorPage(),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester, animating: true);

    expect(find.text('Hover image'), findsOneWidget);
    expect(find.text('Pick a hover image'), findsOneWidget);
    expect(find.text('Linked elements'), findsOneWidget);
    expect(find.text('Link element'), findsOneWidget);
    expect(find.text('Attached files'), findsOneWidget);
    expect(find.text('Save & attach file'), findsOneWidget);
    expect(find.text('Add to calendar (.ics)'), findsOneWidget);
  });
}
