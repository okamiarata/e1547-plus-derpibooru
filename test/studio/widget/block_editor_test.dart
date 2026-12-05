import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// The shared block editor: adding each block kind, editing
/// text inline, deleting blocks and reordering them with the
/// drag handle.
///
/// No live reads: the character / reference / lore pickers
/// read straight from the in-memory database.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late StudioRepository repository;
  late CharacterRepository characters;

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
    characters = CharacterRepository(database: env.sqlite);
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

  /// Pumps until [isSettled] is true (local stores do not count
  /// towards `env.settle`'s HTTP in-flight count).
  Future<void> pumpUntil(WidgetTester tester, bool Function() isSettled) async {
    await tester.runAsync(() async {
      for (int i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (isSettled()) break;
      }
    });
    await tester.pump();
  }

  Finder textBlockField() => find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.labelText == 'Text',
  );

  group('BlockEditor', () {
    testWidgets('adding a text block and typing updates the blocks', (
      tester,
    ) async {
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
      await tester.tap(find.text('Add Text'));
      await tester.pumpAndSettle();

      await tester.enterText(textBlockField(), 'Hello blocks');
      await tester.pump();

      expect(latest, [JournalBlock.text('Hello blocks')]);
    });

    testWidgets('deleting a block removes it', (tester) async {
      List<JournalBlock> latest = const [];
      await tester.pumpWidget(
        wrap(
          _EditorHost(
            initialBlocks: const [
              JournalBlock(type: JournalBlockType.text, data: {'text': 'One'}),
              JournalBlock(type: JournalBlockType.text, data: {'text': 'Two'}),
            ],
            onChanged: (blocks) => latest = blocks,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.delete).first);
      await tester.pump();

      expect(latest.map((block) => block.text), ['Two']);
    });

    testWidgets('reordering blocks with the drag handle moves them', (
      tester,
    ) async {
      List<JournalBlock> latest = const [];
      await tester.pumpWidget(
        wrap(
          _EditorHost(
            initialBlocks: const [
              JournalBlock(
                type: JournalBlockType.text,
                data: {'text': 'First'},
              ),
              JournalBlock(
                type: JournalBlockType.text,
                data: {'text': 'Second'},
              ),
            ],
            onChanged: (blocks) => latest = blocks,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Drag the first block's handle below the second block.
      // A single-jump tester.drag never reorders: the
      // ReorderableDragStartListener's
      // ImmediateMultiDragGestureRecognizer loses the gesture
      // arena to the scrollable on the first jump. Move in
      // small steps instead (the pattern Flutter's own
      // ReorderableListView tests use): the first small move
      // wins the arena, the big moves carry the block down.
      final TestGesture gesture = await tester.startGesture(
        tester.getCenter(find.byIcon(Icons.drag_handle).first),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.moveBy(const Offset(0, 100));
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.moveBy(const Offset(0, 100));
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(latest.map((block) => block.text), ['Second', 'First']);
    });

    testWidgets('adding an image block by URL', (tester) async {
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
      await tester.tap(find.text('Add Image'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == 'Image URL *',
        ),
        'https://example.com/image.png',
      );
      await tester.tap(find.text('Add'));
      // Bounded pumps, not pumpAndSettle: adding the block mounts
      // the new image preview, whose CachedNetworkImage placeholder
      // (HexagonalLoadingIndicator) repeats forever while the
      // example.com image never loads, so pumpAndSettle never
      // returns — the same settlePage pattern notes_test.dart uses.
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(latest, [
        JournalBlock.image(kind: 'url', value: 'https://example.com/image.png'),
      ]);
    });

    testWidgets('adding a post block', (tester) async {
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
      await tester.tap(find.text('Add Post'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == 'Post link *',
        ),
        'https://derpibooru.org/images/3942850',
      );
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();

      expect(latest, [
        JournalBlock.post('https://derpibooru.org/images/3942850'),
      ]);
    });

    testWidgets('adding a character block picks from the gallery', (
      tester,
    ) async {
      final int lena = await characters.insert(
        StudioCharacter(name: 'Lena Local', species: 'Rabbit'),
      );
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
      await tester.tap(find.text('Add Character'));
      await pumpUntil(
        tester,
        () => find.text('Lena Local').evaluate().isNotEmpty,
      );
      await tester.tap(find.text('Lena Local'));
      await tester.pumpAndSettle();

      expect(latest, [JournalBlock.character(lena)]);
    });

    testWidgets('adding a context block picks a lore entry', (tester) async {
      final int entryId = await repository.insertLoreEntry(
        LoreEntry(
          title: 'The Old Forest',
          blocks: [JournalBlock.text('Deep in the forest...')],
        ),
      );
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
      await tester.tap(find.text('Add Context'));
      await pumpUntil(
        tester,
        () => find.text('The Old Forest').evaluate().isNotEmpty,
      );
      await tester.tap(find.text('The Old Forest'));
      await tester.pumpAndSettle();

      expect(latest, [JournalBlock.context(entryId)]);
    });
  });
}

/// A minimal host for the editor: the blocks live here, and
/// [onChanged] records every update.
class _EditorHost extends StatefulWidget {
  const _EditorHost({required this.initialBlocks, required this.onChanged});

  final List<JournalBlock> initialBlocks;

  final ValueChanged<List<JournalBlock>> onChanged;

  @override
  State<_EditorHost> createState() => _EditorHostState();
}

class _EditorHostState extends State<_EditorHost> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SingleChildScrollView(
        child: BlockEditor(
          initialBlocks: widget.initialBlocks,
          onChanged: widget.onChanged,
        ),
      ),
    );
  }
}
