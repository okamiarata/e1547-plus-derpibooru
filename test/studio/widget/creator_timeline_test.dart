import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// Dedicated build 4: the creator Timeline is the studio
/// activity history (the shared History log) with due task
/// reminders pinned above it — not the viewer's followed posts.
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

    final int workId = await repository.insertWork(
      StudioWork(title: 'Timeline work'),
    );
    await repository.updateWork(
      (await repository.getWork(workId))!.copyWith(title: 'Timeline work v2'),
    );
    await repository.insertReference(
      StudioReference(title: 'Timeline reference'),
    );
    await repository.insertTask(
      StudioTask(
        title: 'Due reminder task',
        reminderAt: DateTime.now().subtract(const Duration(hours: 2)),
      ),
    );
    await repository.insertTask(
      StudioTask(
        title: 'Future reminder task',
        reminderAt: DateTime.now().add(const Duration(days: 1)),
      ),
    );
    await repository.insertTask(
      StudioTask(
        title: 'Done reminder task',
        reminderAt: DateTime.now().subtract(const Duration(hours: 1)),
        done: true,
      ),
    );
  });

  tearDownAll(() async {
    await env.dispose();
  });

  Future<void> pumpTimeline(
    WidgetTester tester, {
    AppStorage? withStorage,
  }) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      env.app(
        const CreatorTimelinePage(),
        providers: [Provider<AppStorage>.value(value: withStorage ?? storage)],
      ),
    );
    await env.settle(tester, animating: true);
  }

  testWidgets('reminders due sit above the activity history', (tester) async {
    await pumpTimeline(tester);

    expect(find.text('Timeline'), findsOneWidget);
    expect(find.byTooltip('Open navigation menu'), findsOneWidget);
    expect(find.text('Reminders due'), findsOneWidget);
    expect(find.text('Due reminder task'), findsOneWidget);
    expect(find.text('Future reminder task'), findsNothing);
    expect(find.text('Done reminder task'), findsNothing);
    expect(find.text('Recent changes'), findsOneWidget);
    expect(find.text('Created Timeline work'), findsOneWidget);
    expect(find.text('Updated Timeline work v2'), findsOneWidget);
    expect(find.text('Created Timeline reference'), findsOneWidget);
    expect(find.text('No posts'), findsNothing);

    final double remindersTop = tester
        .getTopLeft(find.text('Reminders due'))
        .dy;
    final double changesTop = tester.getTopLeft(find.text('Recent changes')).dy;
    expect(remindersTop, lessThan(changesTop));
  });

  testWidgets('tapping a due reminder opens its task editor', (tester) async {
    await pumpTimeline(tester);

    await tester.tap(find.text('Due reminder task'));
    await env.settle(tester);

    expect(find.byType(StudioTaskEditorPage), findsOneWidget);
    expect(find.text('Edit task / event'), findsOneWidget);
  });

  testWidgets('empty timeline explains itself instead of No posts', (
    tester,
  ) async {
    final AppDatabase emptySqlite = AppDatabase(NativeDatabase.memory());
    addTearDown(emptySqlite.close);
    final AppStorage emptyStorage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: emptySqlite,
    );

    await pumpTimeline(tester, withStorage: emptyStorage);

    expect(find.text('No changes yet'), findsOneWidget);
    expect(find.textContaining('due task reminders'), findsOneWidget);
    expect(find.text('No posts'), findsNothing);
    expect(find.text('Reminders due'), findsNothing);
  });

  test('activity sections route to their creator section', () {
    StudioActivity entry(String section, {String? detail}) => StudioActivity(
      action: 'created',
      section: section,
      target: 'Thing',
      detail: detail,
    );

    expect(studioActivityRoute(entry('request')), '/requests');
    expect(studioActivityRoute(entry('project')), '/projects');
    expect(studioActivityRoute(entry('reference')), '/references');
    expect(studioActivityRoute(entry('note')), '/journal');
    expect(studioActivityRoute(entry('task')), '/tasks');
    expect(studioActivityRoute(entry('material')), '/materials');
    expect(studioActivityRoute(entry('template')), '/custom-templates');
    expect(studioActivityRoute(entry('contact')), '/contact-list');
    expect(
      studioActivityRoute(entry('published', detail: 'Commission')),
      '/commissions',
    );
    expect(studioActivityRoute(entry('unknown')), isNull);
  });
}
