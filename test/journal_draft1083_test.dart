import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '_support/environment.dart';
import '_support/harness.dart';

/// §1083: journal/note editor autosaves a draft (debounced,
/// flushed on leave), restores it on reopen with a banner and
/// Discard, and a real save clears it. The draft never becomes
/// a list entry on its own.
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

  setUp(() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    for (final String key in prefs.getKeys().toList()) {
      if (key.startsWith('note_draft_1083_')) await prefs.remove(key);
    }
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

  test('draft state round-trips and keys are per editor', () {
    final NoteDraftState state = NoteDraftState(
      title: 'Dragolote Studios',
      body: '',
      subtitle: 'Foda',
      tagsText: 'marca prints',
      workId: null,
      type: StudioNoteType.journal,
      category: FeedCategory.general,
      heroImage: null,
      heroMode: NoteHeroMode.single,
      blocks: [JournalBlock.text('Fortalezas')],
      links: const [NoteLink(targetType: 'work', targetId: 3)],
      images: [NoteImage.url('https://example.com/a.png')],
      nsfw: true,
    );
    final NoteDraftState back = NoteDraftState.fromJson(state.toJson());
    expect(back.fingerprint, state.fingerprint);
    expect(back.isEmptyContent, isFalse);
    expect(
      noteDraftKey(type: StudioNoteType.journal),
      isNot(noteDraftKey(type: StudioNoteType.note)),
    );
    expect(
      noteDraftKey(noteId: 7, type: StudioNoteType.journal),
      isNot(noteDraftKey(type: StudioNoteType.journal)),
    );
  });

  testWidgets('typing autosaves; leaving and reopening restores', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(const NoteEditorPage(initialType: StudioNoteType.journal)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
      find.widgetWithText(TextField, 'Title *'),
      'Dragolote Studios',
    );
    // Debounced autosave fires.
    await tester.pump(const Duration(milliseconds: 1200));
    final NoteDraft? draft = await NoteDraftStore.load(
      noteDraftKey(type: StudioNoteType.journal),
    );
    expect(draft, isNotNull);
    expect(draft!.state.title, 'Dragolote Studios');
    expect(find.textContaining('autosaved'), findsWidgets);

    // Leave without saving (the reported loss), then reopen:
    // the draft comes back with its banner.
    await tester.pumpWidget(wrap(const SizedBox()));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpWidget(
      wrap(const NoteEditorPage(initialType: StudioNoteType.journal)),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Dragolote Studios'), findsWidgets);
    expect(find.textContaining('restored'), findsWidgets);

    // Discard returns to the empty initial state and clears.
    await tester.tap(find.textContaining('Discard'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      await NoteDraftStore.load(noteDraftKey(type: StudioNoteType.journal)),
      isNull,
    );
    expect(find.textContaining('restored'), findsNothing);
  });

  testWidgets('real save clears the draft', (tester) async {
    await tester.pumpWidget(
      wrap(const NoteEditorPage(initialType: StudioNoteType.journal)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
      find.widgetWithText(TextField, 'Title *'),
      'Guardado de verdad',
    );
    await tester.pump(const Duration(milliseconds: 1200));
    expect(
      await NoteDraftStore.load(noteDraftKey(type: StudioNoteType.journal)),
      isNotNull,
    );
    await tester.tap(find.byTooltip('Save journal'));
    await tester.pump(const Duration(milliseconds: 800));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      await NoteDraftStore.load(noteDraftKey(type: StudioNoteType.journal)),
      isNull,
    );
  });

  testWidgets('empty new editor stores no draft', (tester) async {
    await tester.pumpWidget(
      wrap(const NoteEditorPage(initialType: StudioNoteType.journal)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpWidget(wrap(const SizedBox()));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    expect(
      await NoteDraftStore.load(noteDraftKey(type: StudioNoteType.journal)),
      isNull,
    );
  });
}
