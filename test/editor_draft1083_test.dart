import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '_support/environment.dart';
import '_support/harness.dart';

/// §1083: the shared draft/autosave + preview system in lore,
/// stories (dialog + chapter), characters and Creator editors
/// (work, manual, reference) — typing autosaves, leaving and
/// reopening restores with the banner.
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
  });

  tearDownAll(() async {
    await env.dispose();
  });

  setUp(() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    for (final String key in prefs.getKeys().toList()) {
      if (key.contains('draft_1083')) await prefs.remove(key);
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

  Future<void> typeLeaveReopen(
    WidgetTester tester,
    Widget page,
    String fieldLabel,
    String text,
  ) async {
    await tester.pumpWidget(wrap(page));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(find.widgetWithText(TextField, fieldLabel), text);
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pumpWidget(wrap(const SizedBox()));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpWidget(wrap(page));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text(text), findsWidgets);
    expect(find.textContaining('restored'), findsWidgets);
  }

  testWidgets('lore draft restores', (tester) async {
    await typeLeaveReopen(
      tester,
      const LoreEntryEditorPage(),
      'Title *',
      'Dragolote lore',
    );
  });

  testWidgets('chapter draft restores', (tester) async {
    await typeLeaveReopen(
      tester,
      const ChapterEditorPage(storyId: 1),
      'Title *',
      'Capitulo borrador',
    );
  });

  testWidgets('character draft restores', (tester) async {
    await typeLeaveReopen(
      tester,
      const CharacterEditorPage(),
      'Name *',
      'Okami borrador',
    );
  });

  testWidgets('work draft restores', (tester) async {
    await typeLeaveReopen(
      tester,
      const WorkEditorPage(),
      'Title *',
      'Comision borrador',
    );
  });

  testWidgets('manual draft restores', (tester) async {
    await typeLeaveReopen(
      tester,
      ManualWorkEditorPage(
        repository: repository,
        source: ManualWorkPendingSource.imageUrl(
          url: 'https://example.com/a.png',
        ),
      ),
      'Title *',
      'Obra borrador',
    );
  });

  testWidgets('reference draft restores', (tester) async {
    await typeLeaveReopen(
      tester,
      const ReferenceEditorPage(),
      'Title *',
      'Referencia borrador',
    );
  });

  testWidgets('story dialog draft restores', (tester) async {
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => showStoryEditDialog(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.enterText(
      find.widgetWithText(TextField, 'Title *'),
      'Historia borrador',
    );
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('open'));
    await tester.pump(const Duration(milliseconds: 600));
    // The draft load is a real SharedPreferences future.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Historia borrador'), findsWidgets);
    expect(find.textContaining('restored'), findsWidgets);
  });

  testWidgets('wide lore editor shows preview', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(const LoreEntryEditorPage()));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Preview'), findsOneWidget);
  });
}
