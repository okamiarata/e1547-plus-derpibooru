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

/// The Journal / Notes section: old body-only notes still
/// render, journals render as cards with hero/tags/subtitle
/// and the like + "+", and the note editor enforces the
/// 1000-character limit.
///
/// No live reads: everything is inserted straight into the
/// in-memory database.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late StudioRepository repository;

  late int journalId;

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
      StudioNote(title: 'Old note', body: 'Written long ago.'),
    );
    // Inserted BEFORE 'Field notes' so 'Field notes' stays the
    // newest journal (pumpPage waits for it at the top).
    await repository.insertNote(
      StudioNote(
        title: 'Ordered journal',
        type: StudioNoteType.journal,
        blocks: [
          JournalBlock.text('First ordered block'),
          JournalBlock.text('Second ordered block'),
        ],
      ),
    );
    journalId = await repository.insertNote(
      StudioNote(
        title: 'Field notes',
        type: StudioNoteType.journal,
        subtitle: 'A test subtitle',
        tags: ['field', 'test'],
        blocks: [
          JournalBlock.text('Journal body text'),
          JournalBlock.image(
            kind: 'url',
            value: 'https://example.com/hero.png',
          ),
        ],
        heroImage: 'https://example.com/hero.png',
        heroMode: NoteHeroMode.single,
      ),
    );
    final int manualId = await repository.insertManualPublished(
      ManualPublishedWork(
        title: 'Manual sketch',
        url: 'https://example.com/sketch.png',
      ),
    );
    await repository.insertNote(
      StudioNote(
        title: 'Linked journal',
        type: StudioNoteType.journal,
        blocks: [JournalBlock.text('Linked body')],
        links: [NoteLink(targetType: 'manual', targetId: manualId)],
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

  /// Bounded settle for this page: pumpAndSettle never returns
  /// while a journal card's hero image is loading — its
  /// CachedNetworkImage placeholder (HexagonalLoadingIndicator)
  /// repeats forever — so advance a fixed amount of fake time
  /// instead. Two 300ms pumps cover route/dialog animations.
  Future<void> settlePage(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> pumpPage(WidgetTester tester) async {
    await tester.pumpWidget(wrap(const JournalPage()));
    // Wait for the journal card (built first, at the top of the
    // list). The old note is NOT a good wait target: the lazy
    // ListView only builds it once scrolled into view, so
    // waiting for it here never settles.
    await pumpUntil(
      tester,
      () => find.text('Field notes').evaluate().isNotEmpty,
    );
  }

  /// The 'Field notes' journal card: the like / "+" tests
  /// target this card specifically — the page now seeds other
  /// journals too, so an unscoped Like finder would match every
  /// card.
  Finder fieldNotesCard() =>
      find.ancestor(of: find.text('Field notes'), matching: find.byType(Card));

  /// The Like (or More options) IconButton of the journal card:
  /// `find.byTooltip` returns the Tooltip widget itself, not the
  /// button, so `tester.widget` on it is a RawTooltip, not an
  /// IconButton.
  Finder cardButton(String tooltip) => find.descendant(
    of: fieldNotesCard(),
    matching: find.ancestor(
      of: find.byTooltip(tooltip),
      matching: find.byType(IconButton),
    ),
  );

  Finder fieldWithLabel(String label) => find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.labelText == label,
  );

  test('the note limit is 1000 characters', () {
    expect(noteContentLimit, 1000);
  });

  testWidgets('journal page shows old notes and journals', (tester) async {
    await pumpPage(tester);
    expect(find.text('Field notes'), findsOneWidget);
    expect(find.text('A test subtitle'), findsOneWidget);
    // The old note sits below the tall journal card in the
    // lazy ListView, so it is not built until scrolled to
    // (and scrolling unbuilds the card above it, so the
    // card expects above must come first).
    await tester.scrollUntilVisible(
      find.text('Old note'),
      500,
      scrollable: find.byType(Scrollable).last,
    );
    // No pumpAndSettle here: the journal card's hero image is
    // still loading, and its placeholder indicator repeats
    // forever, so settle never returns.
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Old note'), findsOneWidget);
    expect(find.text('Written long ago.'), findsOneWidget);
  });

  testWidgets('journal card shows tags and the like heart', (tester) async {
    await pumpPage(tester);
    expect(find.text('field'), findsOneWidget);
    expect(find.text('test'), findsOneWidget);
    await pumpUntil(tester, () {
      if (cardButton('Like').evaluate().isEmpty) return false;
      return tester.widget<IconButton>(cardButton('Like')).onPressed != null;
    });
    expect(
      find.descendant(
        of: fieldNotesCard(),
        matching: find.byIcon(Icons.favorite_border),
      ),
      findsOneWidget,
    );

    // The Like button sits at the bottom of the tall card,
    // below the fold — scroll it into view before tapping.
    // No pumpAndSettle: the hero image placeholder repeats
    // forever while the image loads, so settle never returns.
    await tester.scrollUntilVisible(
      cardButton('Like'),
      500,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(cardButton('Like'));
    await pumpUntil(tester, () async {
      final FeedMark? mark = await repository.getFeedMark(
        journalMarkKey(journalId),
      );
      return mark?.favorite ?? false;
    });
    final FeedMark? mark = await repository.getFeedMark(
      journalMarkKey(journalId),
    );
    expect(mark?.favorite, isTrue);
    expect(mark?.title, 'Field notes');
    await pumpUntil(
      tester,
      () => find
          .descendant(
            of: fieldNotesCard(),
            matching: find.byIcon(Icons.favorite),
          )
          .evaluate()
          .isNotEmpty,
    );
    expect(
      find.descendant(
        of: fieldNotesCard(),
        matching: find.byIcon(Icons.favorite),
      ),
      findsOneWidget,
    );
  });

  testWidgets('journal + menu marks watch later and read', (tester) async {
    await pumpPage(tester);
    await pumpUntil(tester, () {
      if (cardButton('Like').evaluate().isEmpty) return false;
      return tester.widget<IconButton>(cardButton('Like')).onPressed != null;
    });

    // The menu button sits at the bottom of the tall card,
    // below the fold — scroll it into view before tapping.
    await tester.scrollUntilVisible(
      cardButton('More options'),
      500,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(cardButton('More options'));
    await settlePage(tester);
    await tester.tap(find.text('Watch Later'));
    await pumpUntil(tester, () async {
      final FeedMark? mark = await repository.getFeedMark(
        journalMarkKey(journalId),
      );
      return mark?.watchLater ?? false;
    });

    await tester.scrollUntilVisible(
      cardButton('More options'),
      500,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(cardButton('More options'));
    await settlePage(tester);
    await tester.tap(find.text('Mark as read'));
    await pumpUntil(tester, () async {
      final FeedMark? mark = await repository.getFeedMark(
        journalMarkKey(journalId),
      );
      return mark?.read ?? false;
    });
    final FeedMark? mark = await repository.getFeedMark(
      journalMarkKey(journalId),
    );
    expect(mark?.watchLater, isTrue);
    expect(mark?.read, isTrue);
  });

  testWidgets('journal detail shows the ordered blocks', (tester) async {
    await pumpPage(tester);

    // The card sits below the fold: scroll it into view first —
    // ensureVisible only starts the scroll, so pump before tap.
    await tester.scrollUntilVisible(
      find.text('Ordered journal'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Ordered journal'));
    // The detail page is the only place with an Edit journal
    // button — without it, the block assertions below would pass
    // vacuously: the card preview shows the same block text.
    await pumpUntil(
      tester,
      () => find.byTooltip('Edit journal').evaluate().isNotEmpty,
    );
    expect(find.byTooltip('Edit journal'), findsOneWidget);
    expect(find.text('First ordered block'), findsOneWidget);
    expect(find.text('Second ordered block'), findsOneWidget);
    // Ordered: the first block sits above the second.
    final Offset firstTop = tester.getTopLeft(find.text('First ordered block'));
    final Offset secondTop = tester.getTopLeft(
      find.text('Second ordered block'),
    );
    expect(firstTop.dy, lessThan(secondTop.dy));
  });

  testWidgets('manual note link opens the manual viewer', (tester) async {
    await pumpPage(tester);

    await tester.scrollUntilVisible(
      find.text('Linked journal'),
      500,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Linked journal'));
    await pumpUntil(
      tester,
      () => find.byTooltip('Edit journal').evaluate().isNotEmpty,
    );
    // The linked-content chip resolves lazily to the manual
    // work's title.
    await pumpUntil(
      tester,
      () => find.text('Manual sketch').evaluate().isNotEmpty,
    );
    await tester.tap(find.text('Manual sketch'));
    // The viewer is the only page with an Edit button for the
    // manual entry.
    await pumpUntil(tester, () => find.byTooltip('Edit').evaluate().isNotEmpty);
    expect(find.byTooltip('Edit'), findsOneWidget);
    expect(find.text('Manual sketch'), findsWidgets);
  });

  testWidgets('note editor enforces the 1000-character limit', (tester) async {
    await tester.pumpWidget(
      wrap(const NoteEditorPage(initialType: StudioNoteType.note)),
    );
    await settlePage(tester);

    await tester.enterText(fieldWithLabel('Title *'), 'Long note');
    final String overlong = 'a' * (noteContentLimit + 1);
    await tester.enterText(fieldWithLabel('Note'), overlong);
    await tester.pump();

    // The field truncates at the limit, and the counter says so.
    expect(find.text('$noteContentLimit / $noteContentLimit'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.check).first);
    await pumpUntil(tester, () async {
      final List<StudioNote> notes = await repository.allNotes();
      return notes.any((note) => note.title == 'Long note');
    });
    final List<StudioNote> notes = await repository.allNotes();
    final StudioNote saved = notes.firstWhere(
      (note) => note.title == 'Long note',
    );
    expect(saved.body.length, noteContentLimit);
  });

  testWidgets('creating a journal from the page', (tester) async {
    // A taller viewport: the editor now holds the category
    // chooser and hero picker above the block editor, and on
    // the default surface the Add-block chip sits below the
    // fold. NOTE: this harness runs at devicePixelRatio 3.0,
    // so set it to 1.0 first — setting physicalSize alone
    // shrinks the tree to 266x466 and everything overflows.
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800, 1400);
    addTearDown(tester.view.reset);
    await pumpPage(tester);
    await tester.tap(find.byTooltip('Add note or journal'));
    await settlePage(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(SimpleDialog),
        matching: find.text('Journal'),
      ),
    );
    await settlePage(tester);

    await tester.enterText(fieldWithLabel('Title *'), 'New journal');
    await tester.tap(find.text('Add block'));
    await settlePage(tester);
    await tester.tap(find.text('Add Text'));
    await settlePage(tester);
    await tester.enterText(fieldWithLabel('Text'), 'First entry');
    // Not byIcon(Icons.check).first: the editor has two check
    // icons (AppBar save + the bottom Save button) and .first
    // resolves to the bottom one, below the fold — the tap
    // never saves. The AppBar save has the 'Save journal'
    // tooltip.
    await tester.tap(find.byTooltip('Save journal'));
    await pumpUntil(
      tester,
      () => find.text('New journal').evaluate().isNotEmpty,
    );
    // The editor route is still animating out when the text
    // first matches (editor AppBar + list card both match).
    // Wait until only the list card remains — no pumpAndSettle:
    // the hero image placeholder repeats, so settle times out.
    await pumpUntil(
      tester,
      () => find.text('New journal').evaluate().length == 1,
    );
    expect(find.text('New journal'), findsOneWidget);
  });

  testWidgets(
    'linked content resolves comic, folder, story, material, wiki (§142)',
    (tester) async {
      await CreatorComicsStore.add(
        const CreatorComic(
          id: 'linked-comic-142',
          title: 'Linked Comic 142',
          scope: 'fiction',
        ),
      );
      await SectionFoldersStore.add(
        const SectionFolder(
          id: 'linked-folder-142',
          section: 'materials',
          title: 'Linked Folder 142',
        ),
      );
      final int storyId = await CharacterRepository(
        database: env.sqlite,
      ).insertStory(CharacterStory(title: 'Linked Story 142'));
      final int materialId = await repository.insertMaterial(
        StudioMaterial(name: 'Linked Material 142'),
      );
      final int wikiId = await repository.insertLoreEntry(
        LoreEntry(
          title: 'Linked Wiki 142',
          source: LoreSource.imported,
          sourceUrl: 'https://en.wikifur.com/wiki/Linked',
        ),
      );
      final int noteId = await repository.insertNote(
        StudioNote(
          title: 'Links 142',
          type: StudioNoteType.journal,
          blocks: [JournalBlock.text('All the links')],
          links: [
            const NoteLink(targetType: 'comic', targetLink: 'linked-comic-142'),
            const NoteLink(
              targetType: 'folder',
              targetLink: 'linked-folder-142',
            ),
            NoteLink(targetType: 'story', targetId: storyId),
            NoteLink(targetType: 'material', targetId: materialId),
            NoteLink(targetType: 'wiki', targetId: wikiId),
          ],
        ),
      );
      await tester.pumpWidget(wrap(JournalDetailPage(noteId: noteId)));
      await pumpUntil(
        tester,
        () => find
            .text('Comic · Fiction: Linked Comic 142')
            .evaluate()
            .isNotEmpty,
      );
      expect(
        find.text('Folder · materials: Linked Folder 142'),
        findsOneWidget,
      );
      expect(find.text('Story: Linked Story 142'), findsOneWidget);
      expect(find.text('Material: Linked Material 142'), findsOneWidget);
      expect(find.text('Wiki: Linked Wiki 142'), findsOneWidget);

      await tester.tap(find.text('Comic · Fiction: Linked Comic 142'));
      await settlePage(tester);
      expect(find.text('Linked Comic 142'), findsWidgets);
    },
  );
}
