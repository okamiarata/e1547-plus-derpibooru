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

/// The Lore / Wiki section: local, imported and linked entries
/// list as cards, the source filter works, and entries can be
/// created, imported (from a wiki search result) or added as a
/// link.
///
/// No live reads: everything is inserted straight into the
/// in-memory database; the wiki import is tested through the
/// pure [loreEntryFromWikiResult] helper, not the network.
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
    await repository.insertLoreEntry(
      LoreEntry(
        title: 'The Old Forest',
        blocks: [JournalBlock.text('Deep in the forest...')],
      ),
    );
    await repository.insertLoreEntry(
      LoreEntry(
        title: 'WikiFur article',
        blocks: [JournalBlock.text('Imported summary')],
        source: LoreSource.imported,
        sourceUrl: 'https://en.wikifur.com/wiki/Example',
      ),
    );
    await repository.insertLoreEntry(
      LoreEntry(
        title: 'Fandom page',
        source: LoreSource.link,
        sourceUrl: 'https://example.fandom.com/wiki/Example',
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
      for (int i = 0; i < 180; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (await isSettled()) break;
      }
    });
    await tester.pump();
  }

  Future<void> pumpPage(WidgetTester tester) async {
    await tester.pumpWidget(wrap(const LoreWikiPage()));
    await pumpUntil(
      tester,
      () => find.text('WikiFur article').evaluate().isNotEmpty,
    );
    // §150 segmented row is taller: the oldest card can sit
    // below the fold in the lazy list.
    await tester.scrollUntilVisible(
      find.text('The Old Forest'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
  }

  Finder fieldWithLabel(String label) => find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.labelText == label,
  );

  test('loreEntryFromWikiResult builds an imported entry', () {
    final LoreEntry entry = loreEntryFromWikiResult(
      const WikiSearchResult(
        title: 'Example',
        summary: 'A short summary.',
        url: 'https://en.wikifur.com/wiki/Example',
        wiki: WikiSite(
          id: 'wikifur-en',
          name: 'WikiFur (English)',
          apiUrl: 'https://en.wikifur.com/w/api.php',
          articleUrl: 'https://en.wikifur.com/wiki/',
        ),
      ),
    );
    expect(entry.title, 'Example');
    expect(entry.source, LoreSource.imported);
    expect(entry.sourceUrl, 'https://en.wikifur.com/wiki/Example');
    expect(entry.blocks, [JournalBlock.text('A short summary.')]);
  });

  test('loreEntryFromWikiResult keeps an empty summary empty', () {
    final LoreEntry entry = loreEntryFromWikiResult(
      const WikiSearchResult(
        title: 'No summary',
        summary: '',
        url: 'https://mlp.fandom.com/wiki/No_summary',
        wiki: WikiSite(
          id: 'mlp-fandom',
          name: 'MLP Wiki (Fandom)',
          apiUrl: 'https://mlp.fandom.com/api.php',
          articleUrl: 'https://mlp.fandom.com/wiki/',
          supportsExtracts: false,
        ),
      ),
    );
    expect(entry.blocks, isEmpty);
    expect(entry.source, LoreSource.imported);
  });

  testWidgets('lore page lists entries as cards', (tester) async {
    await pumpPage(tester);
    expect(find.text('The Old Forest'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Fandom page'),
      -200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('WikiFur article'), findsOneWidget);
    expect(find.text('Fandom page'), findsOneWidget);
    // Each source label appears twice: once in the segmented filter,
    // once on its entry's card.
    expect(find.text('Local'), findsWidgets);
    expect(find.text('Imported'), findsWidgets);
    expect(find.text('Link'), findsWidgets);
  });

  testWidgets('source filter shows only imported entries', (tester) async {
    await pumpPage(tester);
    await tester.scrollUntilVisible(
      find.text('Fandom page'),
      -200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(
      find.widgetWithText(SegmentedButton<LoreSource?>, 'Imported'),
    );
    await tester.pump();
    expect(find.text('WikiFur article'), findsOneWidget);
    expect(find.text('The Old Forest'), findsNothing);
    expect(find.text('Fandom page'), findsNothing);
  });

  testWidgets('entry detail shows blocks and source', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.text('The Old Forest'));
    await pumpUntil(
      tester,
      () => find.text('Deep in the forest...').evaluate().isNotEmpty,
    );
    // pumpUntil exits as soon as the text matches — which is
    // immediately, from the list card's preview, while the
    // detail route is still animating in. Settle first so
    // only the detail block matches.
    await tester.pumpAndSettle();
    expect(find.text('Deep in the forest...'), findsOneWidget);
  });

  testWidgets('link entry detail offers opening the wiki', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.text('Fandom page'));
    await pumpUntil(tester, () => find.text('Open wiki').evaluate().isNotEmpty);
    expect(find.text('Open wiki'), findsOneWidget);
  });

  testWidgets('creating a local entry from the page', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.byTooltip('Add lore entry'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(SimpleDialog),
        matching: find.text('Write an entry'),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(fieldWithLabel('Title *'), 'New lore');
    await tester.tap(find.text('Add block'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Text'));
    await tester.pumpAndSettle();
    await tester.enterText(fieldWithLabel('Text'), 'Lore text here');
    await tester.tap(find.byIcon(Icons.check).first);
    await pumpUntil(tester, () => find.text('New lore').evaluate().isNotEmpty);
    // The editor route is still animating out when the text
    // first matches (editor AppBar + list card both match).
    // Settle first so only the list card remains.
    await tester.pumpAndSettle();
    expect(find.text('New lore'), findsOneWidget);
    final List<LoreEntry> entries = await repository.allLoreEntries();
    final LoreEntry saved = entries.firstWhere(
      (entry) => entry.title == 'New lore',
    );
    expect(saved.source, LoreSource.local);
    expect(saved.blocks, [JournalBlock.text('Lore text here')]);
  });

  testWidgets('adding a link entry from the page', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.byTooltip('Add lore entry'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(SimpleDialog),
        matching: find.text('Add a link to a wiki'),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(fieldWithLabel('Title *'), 'Linked wiki');
    await tester.enterText(
      fieldWithLabel('Wiki URL *'),
      'https://example.fandom.com/wiki/Linked',
    );
    await tester.tap(find.text('Add'));
    await pumpUntil(
      tester,
      () => find.text('Linked wiki').evaluate().isNotEmpty,
    );
    // The detail AppBar, the list card and the dialog still
    // animating out all match while the transition runs.
    // Settle first so only the list card remains.
    await tester.pumpAndSettle();
    expect(find.text('Linked wiki'), findsOneWidget);
    final List<LoreEntry> entries = await repository.allLoreEntries();
    final LoreEntry saved = entries.firstWhere(
      (entry) => entry.title == 'Linked wiki',
    );
    expect(saved.source, LoreSource.link);
    expect(saved.sourceUrl, 'https://example.fandom.com/wiki/Linked');
  });
  test('pasted wiki link title and site (§122)', () {
    expect(
      wikiTitleFromUrl('https://en.wikifur.com/wiki/Club_Yiff'),
      'Club Yiff',
    );
    expect(
      wikiTitleFromUrl('https://example.fandom.com/wiki/Legoshi'),
      'Legoshi',
    );
    expect(
      wikiSiteForUrl(
        'https://e621.net/wiki_pages/legoshi',
        builtInWikiSites,
      )?.id,
      'e621-wiki',
    );
    expect(
      wikiSiteForUrl(
        'https://example.fandom.com/wiki/Legoshi',
        builtInWikiSites,
      ),
      isNull,
    );
  });
}
