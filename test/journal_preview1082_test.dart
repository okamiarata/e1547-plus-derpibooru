import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '_support/environment.dart';
import '_support/harness.dart';

/// §1082: PC/tablet journal editor shows a live preview on
/// the right (same Card + blocks as the detail page); phone
/// and narrow windows keep the single column.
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

  Widget wrap(Widget page) => env.app(
    page,
    providers: [
      Provider<AppStorage>.value(value: storage),
      ChangeNotifierProvider<RouterDrawerController>.value(
        value: RouterDrawerController(destinations: const []),
      ),
    ],
  );

  StudioNote journal() => StudioNote(
    title: 'Dragolote Studios',
    type: StudioNoteType.journal,
    blocks: [JournalBlock.text('Fortalezas del estudio')],
  );

  void size(WidgetTester tester, Size value) {
    tester.view.physicalSize = value;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('wide PC/tablet: preview pane renders the draft', (tester) async {
    size(tester, const Size(1400, 900));
    await tester.pumpWidget(wrap(NoteEditorPage(note: journal())));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Preview'), findsOneWidget);
    expect(find.byType(JournalEntryCard), findsOneWidget);
    // Block text appears in the editor and in the preview.
    expect(find.text('Fortalezas del estudio'), findsWidgets);
    // Typing the title repaints the preview live.
    await tester.enterText(
      find.widgetWithText(TextField, 'Dragolote Studios'),
      'Nuevo titulo',
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Nuevo titulo'), findsWidgets);
  });

  testWidgets('phone width: no preview, single column', (tester) async {
    size(tester, const Size(500, 900));
    await tester.pumpWidget(wrap(NoteEditorPage(note: journal())));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Preview'), findsNothing);
    expect(find.byType(JournalEntryCard), findsNothing);
  });

  testWidgets('phone landscape (short side < 600): no preview', (tester) async {
    size(tester, const Size(1000, 400));
    await tester.pumpWidget(wrap(NoteEditorPage(note: journal())));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Preview'), findsNothing);
  });
}
