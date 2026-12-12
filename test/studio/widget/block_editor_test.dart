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
      await tester.pumpAndSettle();
      // §142: import/link a new wiki, or pick an existing entry.
      expect(find.text('Import new wiki'), findsOneWidget);
      await tester.tap(find.text('Pick existing entry'));
      await pumpUntil(
        tester,
        () => find.text('The Old Forest').evaluate().isNotEmpty,
      );
      await tester.tap(find.text('The Old Forest'));
      await tester.pumpAndSettle();

      expect(latest, [JournalBlock.context(entryId)]);
    });

    testWidgets('adding a comic block picks Creator or Fiction (§142)', (
      tester,
    ) async {
      await CreatorComicsStore.add(
        const CreatorComic(
          id: 'block-creator-comic',
          title: 'Block Creator Comic',
          scope: 'creator',
        ),
      );
      await CreatorComicsStore.add(
        const CreatorComic(
          id: 'block-fiction-comic',
          title: 'Block Fiction Comic',
          scope: 'fiction',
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
      await tester.scrollUntilVisible(
        find.text('Add Comic').last,
        120,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('Add Comic').last);
      await pumpUntil(
        tester,
        () => find.text('Block Fiction Comic · Fiction').evaluate().isNotEmpty,
      );
      expect(find.text('Block Creator Comic · Creator'), findsOneWidget);
      await tester.tap(find.text('Block Fiction Comic · Fiction'));
      await tester.pumpAndSettle();

      expect(latest, [JournalBlock.comic('block-fiction-comic', 'fiction')]);
      // The stored form round-trips through the blocks JSON.
      expect(journalBlocksFromJson(journalBlocksToJson(latest)), latest);
    });

    testWidgets('table cells accept element blocks, not only text (§143)', (
      tester,
    ) async {
      List<JournalBlock> latest = [
        JournalBlock.table([
          ['Name', 'Link'],
        ]),
      ];
      await tester.pumpWidget(
        wrap(
          _EditorHost(
            initialBlocks: latest,
            onChanged: (blocks) => latest = blocks,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Add element').last);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Add Link').last,
        120,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('Add Link').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == 'Link URL *',
        ),
        'https://example.com/cell',
      );
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == 'Card title (optional)',
        ),
        'Cell link',
      );
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();

      final JournalBlock table = latest.single;
      expect(table.tableRows, [
        ['Name', 'Link'],
      ]);
      expect(table.tableCellBlocks[0][0], isEmpty);
      expect(table.tableCellBlocks[0][1], [
        JournalBlock.link(url: 'https://example.com/cell', title: 'Cell link'),
      ]);
      expect(journalBlocksFromJson(journalBlocksToJson(latest)), latest);
      final JournalBlock nested = JournalBlock.table(
        [
          ['x'],
        ],
        cellBlocks: [
          [
            [
              JournalBlock.table([
                ['inner'],
              ]),
            ],
          ],
        ],
      );
      expect(nested.tableCellBlocks[0][0], isEmpty);

      await tester.pumpWidget(
        wrap(Scaffold(body: BlockListView(blocks: latest))),
      );
      await tester.pumpAndSettle();
      expect(find.text('Cell link'), findsOneWidget);
    });

    testWidgets('grid imports from Creator, comics and folders (§143)', (
      tester,
    ) async {
      final int manualId = await repository.insertManualPublished(
        ManualPublishedWork(
          title: 'Grid Creator Work',
          url: 'https://example.com/creator.png',
        ),
      );
      await CreatorComicsStore.add(
        const CreatorComic(
          id: 'grid-comic-143',
          title: 'Grid Comic 143',
          scope: 'creator',
          pages: [
            CreatorComicPage(
              title: 'Page 1',
              imageUrl: 'https://example.com/page1.png',
            ),
          ],
        ),
      );
      await SectionFoldersStore.add(
        SectionFolder(
          id: 'grid-folder-143',
          section: 'artworks',
          title: 'Grid Folder 143',
          itemIds: ['$manualId'],
        ),
      );
      late List<GridImportCandidate> candidates;
      await tester.pumpWidget(
        wrap(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                candidates = await gridImportCandidates(context);
              },
              child: const Text('load candidates'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('load candidates'));
      await pumpUntil(tester, () => candidates.isNotEmpty);
      final List<String> groups = candidates.map((c) => c.group).toList();
      expect(groups.any((group) => group.startsWith('Creator ·')), isTrue);
      expect(groups, contains('Comic · Grid Comic 143 (Creator)'));
      expect(groups, contains('Folder · artworks: Grid Folder 143'));
      expect(
        candidates.any((c) => c.label == 'Grid Comic 143 · page 1'),
        isTrue,
      );
      // §166: the comic and the folder themselves are
      // importable elements, not only their images.
      expect(
        candidates.any(
          (c) =>
              c.element.type == JournalBlockType.comic &&
              c.element.comicId == 'grid-comic-143',
        ),
        isTrue,
      );
      expect(
        candidates.any(
          (c) =>
              c.element.type == JournalBlockType.folder &&
              c.element.folderId == 'grid-folder-143',
        ),
        isTrue,
      );
    });

    test('music block, hover kinds and YouTube cover (§143)', () {
      final JournalBlock music = JournalBlock.music(
        url: 'https://example.com/song.mp3',
        title: 'Song',
        poster: 'cover.png',
        posterKind: 'file',
      );
      expect(music.type, JournalBlockType.music);
      expect(music.mediaKind, 'url');
      expect(music.mediaPosterKind, 'file');
      expect(journalBlocksFromJson(journalBlocksToJson([music])), [music]);
      expect(
        youtubeThumbnailUrl('https://www.youtube.com/watch?v=abc123'),
        'https://i.ytimg.com/vi/abc123/hqdefault.jpg',
      );
      expect(
        youtubeThumbnailUrl('https://youtu.be/xyz789'),
        'https://i.ytimg.com/vi/xyz789/hqdefault.jpg',
      );
      expect(youtubeThumbnailUrl('https://example.com/song.mp3'), isNull);
      // Creator manual works carry the same types + hover (§143).
      final ManualPublishedWork manual = ManualPublishedWork(
        title: 'Song 143',
        contentType: 'music',
        cover: NoteImage.url('https://example.com/cover.jpg'),
      );
      final ManualPublishedWork back = ManualPublishedWork.fromJson(
        manual.toJson(),
      );
      expect(back.contentType, 'music');
      expect(back.cover!.value, 'https://example.com/cover.jpg');
      expect(ManualPublishedWork().contentType, 'image');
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
