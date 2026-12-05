import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// The creator Home with no outgoing artist requests: the
/// Artist Requests summary card is hidden entirely
/// (per-source-sections-only-when-non-empty), while the rest of
/// the Home still renders.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late StudioRepository repository;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    repository = StudioRepository(database: env.sqlite);

    await repository.insertNote(
      StudioNote(title: 'Short note', body: 'A short note.'),
    );
    await repository.insertWork(
      StudioWork(
        title: 'Plain work',
        urgency: StudioWorkUrgency.high,
        dueDate: DateTime.now().add(const Duration(days: 3)),
      ),
    );
  });

  tearDownAll(() async {
    await env.dispose();
  });

  testWidgets('no artist requests means no artist requests card', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      env.app(
        const CreatorHomePage(),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester, animating: true);

    expect(find.text('Artist Requests'), findsNothing);
    expect(find.text('Journal / Notes'), findsOneWidget);
    expect(find.text('Plain work'), findsOneWidget);
  });
}
