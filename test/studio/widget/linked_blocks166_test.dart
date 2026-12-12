import 'dart:convert';

import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// §166: every linked block type previews natively, carries a
/// persistent caption and opens its element; grids hold mixed
/// elements. §167: importing an F-List character auto-links
/// its image pool.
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

  Widget wrap(Widget page) => env.app(
    page,
    providers: [
      Provider<AppStorage>.value(value: storage),
      ChangeNotifierProvider<RouterDrawerController>.value(
        value: RouterDrawerController(destinations: const []),
      ),
    ],
  );

  Future<void> pumpUntil(WidgetTester tester, bool Function() isSettled) async {
    await tester.runAsync(() async {
      for (int i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (isSettled()) break;
      }
    });
    await tester.pump();
  }

  test('captions persist in JSON for every linked type (§166)', () {
    final List<JournalBlock> blocks = [
      JournalBlock.character(1, caption: 'c-character'),
      JournalBlock.post('https://e621.net/posts/1', caption: 'c-post'),
      JournalBlock.reference(2, caption: 'c-reference'),
      JournalBlock.context(3, caption: 'c-context'),
      JournalBlock.link(url: 'https://example.com', caption: 'c-link'),
      JournalBlock.file(title: 'f', storedName: 'f.pdf', caption: 'c-file'),
      JournalBlock.grid(const [], caption: 'c-grid'),
      JournalBlock.table(const [
        ['a'],
      ], caption: 'c-table'),
    ];
    final List<JournalBlock> restored = journalBlocksFromJson(
      jsonDecode(jsonEncode(journalBlocksToJson(blocks))),
    );
    expect(
      restored.map((block) => block.blockCaption),
      blocks.map((block) => block.blockCaption),
    );
  });

  test('grid holds mixed elements with their types (§166)', () {
    final JournalBlock grid = JournalBlock.grid([
      JournalBlock.image(kind: 'url', value: 'https://example.com/a.png'),
      JournalBlock.post('https://e621.net/posts/1'),
      JournalBlock.creatorItem(JournalBlockType.material, 7),
      JournalBlock.folder('f1', 'artworks'),
      JournalBlock.comic('c1', 'creator'),
      JournalBlock.character(9),
      JournalBlock.text('dropped'),
    ], caption: 'mixed');
    final JournalBlock restored = journalBlocksFromJson(
      jsonDecode(jsonEncode(journalBlocksToJson([grid]))),
    ).single;
    expect(restored.gridElements.map((element) => element.type), [
      JournalBlockType.image,
      JournalBlockType.post,
      JournalBlockType.material,
      JournalBlockType.folder,
      JournalBlockType.comic,
      JournalBlockType.character,
    ]);
    expect(restored.blockCaption, 'mixed');
    // Pre-§166 entries (no type) read back as images.
    final JournalBlock legacy = JournalBlock(
      type: JournalBlockType.grid,
      data: {
        'images': [
          {'kind': 'file', 'value': 'old.png'},
        ],
      },
    );
    expect(legacy.gridElements.single.type, JournalBlockType.image);
  });

  test('F-List import auto-links its pool, deduped (§167)', () {
    final CharacterProfileSyncResult result = CharacterProfileSyncResult(
      name: 'Pool Pup',
      source: 'f-list.net',
      link: 'https://www.f-list.net/c/Pool%20Pup/',
    );
    final StudioCharacter once = result.applyTo(
      StudioCharacter(name: 'Pool Pup'),
    );
    expect(once.linkedItems, hasLength(1));
    expect(once.linkedItems.single.kind, 'pool');
    expect(once.linkedItems.single.ref, 'Pool Pup');
    expect(once.linkedItems.single.source, 'f-list.net');
    final StudioCharacter twice = result.applyTo(once);
    expect(twice.linkedItems, hasLength(1));
  });

  testWidgets('editor captions edit and persist (§166)', (tester) async {
    List<JournalBlock> latest = const [];
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: SingleChildScrollView(
            child: BlockEditor(
              initialBlocks: [
                JournalBlock.link(url: 'https://example.com', title: 'Ex'),
                JournalBlock.file(title: 'doc.pdf', storedName: 'doc.pdf'),
                JournalBlock.grid(const []),
                JournalBlock.table(const [
                  ['cell'],
                ]),
              ],
              onChanged: (blocks) => latest = blocks,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final Finder captions = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.labelText == 'Caption (optional)',
    );
    expect(captions, findsNWidgets(4));
    await tester.enterText(captions.first, 'link caption');
    await tester.pump();
    expect(latest.first.blockCaption, 'link caption');
    expect(latest.first.linkTitle, 'Ex');
  });

  testWidgets('wiki block renders as a wiki Card with caption (§166)', (
    tester,
  ) async {
    final int entryId = (await tester.runAsync(
      () => repository.insertLoreEntry(
        LoreEntry(
          title: 'My Little Pony',
          blocks: [JournalBlock.text('Equestria lore')],
          source: LoreSource.imported,
          sourceUrl: 'https://mlp.fandom.com/wiki/My_Little_Pony',
        ),
      ),
    ))!;
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: BlockListView(
            blocks: [JournalBlock.context(entryId, caption: 'wiki caption')],
            shrinkWrap: true,
          ),
        ),
      ),
    );
    await pumpUntil(
      tester,
      () => find.byType(WikiArticleCard).evaluate().isNotEmpty,
    );
    expect(find.byType(WikiArticleCard), findsOneWidget);
    expect(find.text('My Little Pony'), findsWidgets);
    expect(find.text('wiki caption'), findsOneWidget);
  });

  testWidgets('manual block opens its viewer, caption shown (§166)', (
    tester,
  ) async {
    final int manualId = (await tester.runAsync(
      () => repository.insertManualPublished(
        ManualPublishedWork(title: 'Local Work 166'),
      ),
    ))!;
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: BlockListView(
            blocks: [
              JournalBlock.creatorItem(
                JournalBlockType.manual,
                manualId,
                caption: 'manual caption',
              ),
            ],
            shrinkWrap: true,
          ),
        ),
      ),
    );
    await pumpUntil(
      tester,
      () => find.text('Local Work 166').evaluate().isNotEmpty,
    );
    expect(find.text('manual caption'), findsOneWidget);
    await tester.tap(find.text('Local Work 166'));
    await pumpUntil(
      tester,
      () => find.byType(ManualWorkViewerPage).evaluate().isNotEmpty,
    );
    expect(find.byType(ManualWorkViewerPage), findsOneWidget);
  });
}
