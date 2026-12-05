import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// The creator Home, round 25: the Journal / Notes summary card
/// (note + journal counts, opens the global Journal page), the
/// Urgent section with OVERDUE works (any urgency) and overdue
/// outgoing artist requests (both with the Overdue badge), the
/// preview strip on work rows (up to 3 thumbnails + count chip),
/// and the Artist Requests summary card (only when outgoing
/// requests exist — the no-requests case lives in
/// `creator_home_no_artist_requests_test.dart`).
///
/// No live reads: everything is inserted straight into the
/// in-memory database, and the strip's URL references need no
/// resolution (a URL reference thumbs directly).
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
    await repository.insertNote(
      StudioNote(
        title: 'Test journal',
        type: StudioNoteType.journal,
        blocks: [JournalBlock.text('Journal text')],
      ),
    );

    final DateTime yesterday = DateTime.now().subtract(const Duration(days: 1));
    // 10 days ago: overdue, but before this week's Monday — so
    // the work is urgent only, never "due this week" (a due date
    // of yesterday would put it in both sections).
    final DateTime tenDaysAgo = DateTime.now().subtract(
      const Duration(days: 10),
    );
    final int workId = await repository.insertWork(
      StudioWork(
        title: 'Strip work',
        urgency: StudioWorkUrgency.low,
        dueDate: tenDaysAgo,
      ),
    );
    for (int i = 1; i <= 4; i++) {
      await repository.insertReference(
        StudioReference(
          title: 'Ref $i',
          kind: StudioReferenceKind.url,
          path: 'https://example.com/r$i.png',
          workId: workId,
        ),
      );
    }
    await repository.insertArtistRequest(
      ArtistRequest(
        artistContactId: 1,
        description: 'Overdue commission',
        agreedDate: yesterday,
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

  Future<void> pumpHome(WidgetTester tester) async {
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
  }

  testWidgets('journal/notes card shows note + journal counts', (tester) async {
    await pumpHome(tester);

    expect(find.text('Journal / Notes'), findsOneWidget);
    expect(find.text('1 note • 1 journal'), findsOneWidget);
    // The old label is gone.
    expect(find.text('Notes'), findsNothing);
  });

  testWidgets('tapping the journal/notes card opens the journal page', (
    tester,
  ) async {
    await pumpHome(tester);

    await tester.tap(find.text('Journal / Notes'));
    await env.settle(tester, animating: true);
    // The journal itself only renders on the Journal page.
    expect(find.text('Test journal'), findsOneWidget);
  });

  testWidgets('urgent shows the overdue work with badge and strip', (
    tester,
  ) async {
    await pumpHome(tester);

    expect(find.text('Urgent'), findsOneWidget);
    // Low urgency, but overdue — urgent anyway.
    expect(find.text('Strip work'), findsOneWidget);
    // Four attachments, three thumbnails: the +1 count chip.
    expect(find.text('+1'), findsOneWidget);
  });

  testWidgets('urgent shows overdue artist requests + the card', (
    tester,
  ) async {
    await pumpHome(tester);

    expect(find.text('Overdue commission'), findsOneWidget);
    expect(find.text('Artist Requests'), findsOneWidget);
    expect(find.text('1 overdue'), findsOneWidget);
    // One Overdue badge on the work row, one on the request row.
    expect(find.text('Overdue'), findsNWidgets(2));
  });
}
