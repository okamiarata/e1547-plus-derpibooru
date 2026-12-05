import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// Round 25, agent F items 7 + 8: creator overdue — a work whose
/// due date has passed and whose status is not delivered /
/// published shows an "Overdue" chip in the Requests/Projects
/// lists and on the detail page (a delivered work never does,
/// and a due date of today does not yet) — and the work editor's
/// inline "Create new" character action, which opens the
/// character editor and returns with the new character selected.
///
/// No live reads: works are inserted straight into the
/// in-memory database.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late StudioRepository repository;
  late int overdueId;
  late int deliveredId;
  late int todayId;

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
    final DateTime yesterday = DateTime.now().subtract(const Duration(days: 1));
    overdueId = await repository.insertWork(
      StudioWork(title: 'Overdue request', dueDate: yesterday),
    );
    deliveredId = await repository.insertWork(
      StudioWork(
        title: 'Delivered old request',
        dueDate: yesterday,
        status: StudioWorkStatus.delivered,
      ),
    );
    todayId = await repository.insertWork(
      StudioWork(title: 'Due today request', dueDate: DateTime.now()),
    );
    await repository.insertWork(
      StudioWork(
        title: 'Old project',
        kind: StudioWorkKind.project,
        dueDate: yesterday,
        status: StudioWorkStatus.inProgress,
      ),
    );
  });

  tearDownAll(() async {
    await env.dispose();
  });

  setUp(() async {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  Widget wrap(Widget page) => env.app(
    page,
    providers: [
      Provider<AppStorage>.value(value: storage),
      ChangeNotifierProvider<RouterDrawerController>.value(
        value: RouterDrawerController(destinations: const []),
      ),
    ],
  );

  /// A tall surface so the whole editor form builds at once.
  void tallSurface(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
  }

  Finder fieldWithLabel(String label) => find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.labelText == label,
  );

  Future<void> pumpRequests(WidgetTester tester) async {
    await tester.pumpWidget(
      wrap(const WorksPage(kinds: [StudioWorkKind.request], title: 'Requests')),
    );
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> pumpDetail(WidgetTester tester, int workId) async {
    await tester.pumpWidget(wrap(WorkDetailPage(workId: workId)));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('Requests list marks only the overdue work', (tester) async {
    await pumpRequests(tester);
    expect(find.text('Overdue request'), findsOneWidget);
    expect(find.text('Delivered old request'), findsOneWidget);
    expect(find.text('Due today request'), findsOneWidget);
    // One Overdue chip: the pending work past its date. The
    // delivered work and the one due today have none.
    expect(find.text('Overdue'), findsOneWidget);
  });

  testWidgets('Projects list marks the overdue project', (tester) async {
    await tester.pumpWidget(
      wrap(const WorksPage(kinds: [StudioWorkKind.project], title: 'Projects')),
    );
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Old project'), findsOneWidget);
    expect(find.text('Overdue'), findsOneWidget);
  });

  testWidgets('detail shows Overdue for the overdue work', (tester) async {
    await pumpDetail(tester, overdueId);
    expect(find.text('Overdue request'), findsOneWidget);
    expect(find.text('Overdue'), findsOneWidget);
  });

  testWidgets('detail shows no Overdue for a delivered work', (tester) async {
    await pumpDetail(tester, deliveredId);
    expect(find.text('Delivered old request'), findsOneWidget);
    expect(find.text('Overdue'), findsNothing);
  });

  testWidgets('detail shows no Overdue for a work due today', (tester) async {
    await pumpDetail(tester, todayId);
    expect(find.text('Due today request'), findsOneWidget);
    expect(find.text('Overdue'), findsNothing);
  });

  testWidgets('work editor creates a character inline and selects it', (
    tester,
  ) async {
    tallSurface(tester);
    await tester.pumpWidget(wrap(const WorkEditorPage()));
    await env.settle(tester, animating: true);
    await tester.enterText(fieldWithLabel('Title *'), 'Inline test');
    await tester.tap(find.text('Create new'));
    await env.settle(tester, animating: true);
    expect(find.text('New character'), findsOneWidget);
    await tester.enterText(fieldWithLabel('Name *'), 'Nova');
    await tester.tap(find.byTooltip('Save character'));
    await env.settle(tester, animating: true);
    // Back in the work editor, with the new character selected.
    expect(find.text('Nova'), findsOneWidget);
    await tester.tap(find.byTooltip('Save work'));
    await env.settle(tester, animating: true);
    await tester.runAsync(() async {
      final List<StudioWork> works = await repository.allWorks();
      final StudioWork saved = works.firstWhere(
        (work) => work.title == 'Inline test',
      );
      expect(saved.characterId, isNotNull);
      final StudioCharacter? character = await CharacterRepository(
        database: env.sqlite,
      ).get(saved.characterId!);
      expect(character?.name, 'Nova');
    });
  });
}
