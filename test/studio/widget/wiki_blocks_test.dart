import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// Part C widget tests: the heading and table block kinds —
/// rendering in [BlockListView] and adding/editing in
/// [BlockEditor] — plus the table block JSON round-trip.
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

  const List<JournalBlock> sampleBlocks = [
    JournalBlock(
      type: JournalBlockType.heading,
      data: {'text': 'Big section', 'level': 1},
    ),
    JournalBlock(
      type: JournalBlockType.heading,
      data: {'text': 'Small section', 'level': 6},
    ),
    JournalBlock(type: JournalBlockType.text, data: {'text': 'Body text.'}),
    JournalBlock(
      type: JournalBlockType.table,
      data: {
        'rows': [
          ['Name', 'Range'],
          ['Grey wolf', 'North'],
          ['Red wolf', 'South'],
        ],
        'hasHeader': true,
      },
    ),
  ];

  test('a table block round-trips through blocks JSON', () {
    const JournalBlock table = JournalBlock(
      type: JournalBlockType.table,
      data: {
        'rows': [
          ['Name', 'Range'],
          ['Grey wolf', 'North'],
        ],
        'hasHeader': true,
      },
    );
    final List<JournalBlock> decoded = journalBlocksFromJson(
      journalBlocksToJson([table]),
    );
    expect(decoded, [table]);
    expect(decoded.single.tableRows, [
      ['Name', 'Range'],
      ['Grey wolf', 'North'],
    ]);
    expect(decoded.single.tableHasHeader, isTrue);
  });

  testWidgets('the renderer shows headings bold and larger by level', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(const Scaffold(body: BlockListView(blocks: sampleBlocks))),
    );
    await tester.pumpAndSettle();

    final Text big = tester.widget<Text>(find.text('Big section'));
    expect(big.style?.fontSize, 24);
    expect(big.style?.fontWeight, FontWeight.bold);
    final Text small = tester.widget<Text>(find.text('Small section'));
    expect(small.style?.fontSize, 14);
    expect(small.style?.fontWeight, FontWeight.bold);
    expect(find.text('Body text.'), findsOneWidget);
  });

  testWidgets('the renderer shows the table header and cells', (tester) async {
    await tester.pumpWidget(
      wrap(const Scaffold(body: BlockListView(blocks: sampleBlocks))),
    );
    await tester.pumpAndSettle();

    expect(find.text('Name'), findsOneWidget);
    expect(find.text('Range'), findsOneWidget);
    expect(find.text('Grey wolf'), findsOneWidget);
    expect(find.text('North'), findsOneWidget);
    expect(find.text('Red wolf'), findsOneWidget);
    expect(find.text('South'), findsOneWidget);
    // The header row is bold.
    final Text header = tester.widget<Text>(find.text('Name'));
    expect(header.style?.fontWeight, FontWeight.bold);
    final Text cell = tester.widget<Text>(find.text('Grey wolf'));
    expect(cell.style?.fontWeight, isNot(FontWeight.bold));
  });

  testWidgets('the editor offers heading and table in the add menu', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(_EditorHost(initialBlocks: const [], onChanged: (_) {})),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add block'));
    await tester.pumpAndSettle();
    expect(find.text('Add Heading'), findsOneWidget);
    expect(find.text('Add Table'), findsOneWidget);
  });

  testWidgets('adding a heading through the dialog', (tester) async {
    List<JournalBlock> latest = const [];
    await tester.pumpWidget(
      wrap(
        _EditorHost(
          initialBlocks: const [],
          onChanged: (blocks) => latest = blocks,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add block'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Heading'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'Heading text',
      ),
      'My section',
    );
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(latest.length, 1);
    expect(latest.single.type, JournalBlockType.heading);
    expect(latest.single.text, 'My section');
    expect(latest.single.headingLevel, 2);
  });

  testWidgets('adding a table and editing a cell', (tester) async {
    List<JournalBlock> latest = const [];
    await tester.pumpWidget(
      wrap(
        _EditorHost(
          initialBlocks: const [],
          onChanged: (blocks) => latest = blocks,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add block'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Table'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(latest.length, 1);
    expect(latest.single.type, JournalBlockType.table);
    expect(latest.single.tableRows, [
      ['', ''],
      ['', ''],
    ]);

    // The first cell (the top-left header cell) takes text.
    // TextFormField keeps its decoration internal, so the
    // cells are found by type, in row order.
    final Finder firstCell = find.byType(TextFormField);
    expect(firstCell, findsNWidgets(4));
    await tester.enterText(firstCell.first, 'Name');
    await tester.pump();

    expect(latest.single.tableRows[0][0], 'Name');
  });
}

/// A bare editor host for the tests (same shape as the block
/// editor test's host).
class _EditorHost extends StatelessWidget {
  const _EditorHost({required this.initialBlocks, required this.onChanged});

  final List<JournalBlock> initialBlocks;

  final ValueChanged<List<JournalBlock>> onChanged;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SingleChildScrollView(
        child: BlockEditor(initialBlocks: initialBlocks, onChanged: onChanged),
      ),
    );
  }
}
