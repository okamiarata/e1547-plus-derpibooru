import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// §490: plain notes had no options button — a NoteCard only
/// offered Move to folder, so a note could not be shared or
/// exported (journals already had the "+" menu). Now the
/// shared NoteOptionsButton gives notes folder/Share/Export,
/// on the card everywhere it renders and in the editor.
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

  StudioNote plainNote() => StudioNote(
    id: 7,
    title: 'Plain note',
    body: 'Exportable body.',
    images: [NoteImage.url('https://example.com/note.png')],
  );

  testWidgets('a plain note card has the + options button', (tester) async {
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: NoteCard(note: plainNote(), onTap: () {}),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(NoteOptionsButton), findsOneWidget);
    expect(find.byIcon(Icons.add), findsOneWidget);
    // The old lone folder button is gone; folder lives in +.
    expect(find.byIcon(Icons.folder_outlined), findsNothing);

    await tester.tap(find.byIcon(Icons.add));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Move to folder'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);
  });

  testWidgets('Export on a note opens the document chooser', (tester) async {
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: NoteCard(note: plainNote(), onTap: () {}),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byIcon(Icons.add));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Export'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    // Same chooser journals use: text/Markdown/PDF/EPUB.
    expect(find.text('Export as text'), findsOneWidget);
    expect(find.text('Export as Markdown'), findsOneWidget);
    expect(find.text('Export as PDF'), findsOneWidget);
    expect(find.text('Export as ebook (EPUB)'), findsOneWidget);
  });

  testWidgets('the note editor also has the + options button', (tester) async {
    await tester.pumpWidget(wrap(NoteEditorPage(note: plainNote())));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(NoteOptionsButton), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(NoteOptionsButton),
        matching: find.byIcon(Icons.add),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);
  });
}
