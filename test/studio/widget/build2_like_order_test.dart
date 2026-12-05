import 'dart:async';

import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// Build 2, item 9: liking a journal must NEVER move it in the
/// Journal / Notes list. Okami's video shows the list
/// reshuffling under his finger when he likes owo2 — the order
/// rotates instead of staying put, and one frame even shows the
/// heart doubled.
///
/// The chain: the like writes a feed mark, which bumps
/// [StudioRepository.version]; the Journal page listened to
/// that version and reloaded the whole list via [allNotes()],
/// ordered by `updated_at DESC` with no tiebreak — and notes
/// created within moments of each other tie, so the reload
/// returns a different permutation. Two fixes, both pinned
/// here:
/// (a) every studio list order now tiebreaks on the primary
/// key (`ORDER BY updated_at DESC, id DESC`), so a reload
/// returns the same order; (b) the Journal page (and detail
/// page) listen to the notes-only [StudioRepository.notesVersion]
/// instead, so a mark-only change does not reload the list at
/// all — the card setStates its own mark.
///
/// No live reads: everything is inserted straight into the
/// in-memory database; the journals have no images.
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
      StudioNote(title: 'First', type: StudioNoteType.journal),
    );
    await repository.insertNote(
      StudioNote(title: 'Second', type: StudioNoteType.journal),
    );
    await repository.insertNote(
      StudioNote(title: 'Third', type: StudioNoteType.journal),
    );
    // Identical updated dates, like Okami's test journals
    // created within moments of each other: without a
    // tiebreak the order is whatever SQLite feels like.
    await env.sqlite.customStatement(
      'UPDATE studio_notes_table SET updated_at = '
      "'2026-12-01T00:00:00.000'",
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

  Future<void> pumpUntil(
    WidgetTester tester,
    FutureOr<bool> Function() isSettled,
  ) async {
    await tester.runAsync(() async {
      for (int i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (await isSettled()) break;
      }
    });
    await tester.pump();
  }

  Future<void> pumpPage(WidgetTester tester) async {
    await tester.pumpWidget(wrap(const JournalPage()));
    // 'Third' is the newest by the id tiebreak, so it sits on
    // top; wait for it, then let the cards' marks load.
    await pumpUntil(tester, () => find.text('Third').evaluate().isNotEmpty);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  /// The Like (or Unlike) IconButton of one journal card,
  /// scoped by the card's title — an unscoped finder would
  /// match every card's button.
  Finder cardButton(String title, String tooltip) => find.descendant(
    of: find.ancestor(
      of: find.text(title),
      matching: find.byType(JournalEntryCard),
    ),
    matching: find.ancestor(
      of: find.byTooltip(tooltip),
      matching: find.byType(IconButton),
    ),
  );

  double top(WidgetTester tester, String title) =>
      tester.getTopLeft(find.text(title)).dy;

  test('allNotes is deterministic when updated_at ties', () async {
    final List<String> first = (await repository.allNotes())
        .map((note) => note.title)
        .toList();
    final List<String> second = (await repository.allNotes())
        .map((note) => note.title)
        .toList();
    // The id tiebreak: newest id first, same order every time.
    expect(first, ['Third', 'Second', 'First']);
    expect(second, first);
  });

  testWidgets('liking the middle journal does not move anything', (
    tester,
  ) async {
    await pumpPage(tester);
    expect(find.text('First'), findsOneWidget);
    expect(find.text('Second'), findsOneWidget);
    expect(find.text('Third'), findsOneWidget);
    // The id tiebreak puts the last-inserted journal on top.
    expect(top(tester, 'Third'), lessThan(top(tester, 'Second')));
    expect(top(tester, 'Second'), lessThan(top(tester, 'First')));

    await tester.tap(cardButton('Second', 'Like'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    // The heart turns red, exactly once — no doubled heart
    // from a mid-reload frame — and the other two stay empty.
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    expect(find.byIcon(Icons.favorite_border), findsNWidgets(2));
    expect(cardButton('Second', 'Unlike'), findsOneWidget);

    // The order is exactly where it was: the liked item did
    // not move to the top, and nothing else rotated either.
    expect(top(tester, 'Third'), lessThan(top(tester, 'Second')));
    expect(top(tester, 'Second'), lessThan(top(tester, 'First')));
  });
}
