import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// §594–§598: Comics All/Favourites correct design + options,
/// Wiki translucent box without extra info, Feeds/Journals/
/// Notes info inside the translucent box.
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

  Finder inStrip(Finder finder) =>
      find.descendant(of: find.byType(TranslucentCoverStrip), matching: finder);

  testWidgets('§594/§598 comic tile is ElementTile with options', (
    tester,
  ) async {
    const CreatorComic comic = CreatorComic(
      id: 'c594',
      title: 'Comic 594',
      scope: 'fiction',
      liked: true,
    );
    await tester.pumpWidget(
      wrap(
        const Scaffold(
          body: SizedBox(
            width: 180,
            height: 216,
            child: CreatorComicTile(comic: comic, scope: 'fiction'),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(ElementTile), findsOneWidget);
    expect(find.byTooltip('Comic options'), findsOneWidget);
    expect(find.byIcon(Icons.more_vert), findsOneWidget);
    expect(find.text('Comic 594'), findsOneWidget);
    expect(find.textContaining('0 files'), findsOneWidget);
    // No old Card + Chip design.
    expect(find.byType(Chip), findsNothing);
  });

  testWidgets('§595 wiki box has no extra info', (tester) async {
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: WikiArticleCard(
            title: 'Wolf',
            wikiName: 'WikiFur',
            url: 'https://en.wikifur.com/wiki/Wolf',
            summary: 'Extra excerpt that must not show.',
            footerText: 'Extra footer',
            onTap: () {},
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(TranslucentCoverStrip), findsOneWidget);
    expect(inStrip(find.text('Wolf')), findsOneWidget);
    expect(inStrip(find.text('WikiFur')), findsOneWidget);
    expect(find.textContaining('Extra excerpt'), findsNothing);
    expect(find.text('Extra footer'), findsNothing);
  });

  testWidgets('§617 wiki like and + same row, thin strip', (tester) async {
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: SizedBox(
            width: 320,
            child: WikiArticleCard(
              title: 'A very long wiki article title that wraps',
              wikiName: 'A Long Wiki Source Name',
              url: 'https://en.wikifur.com/wiki/Wolf617',
              onTap: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    final Offset like = tester.getCenter(
      inStrip(find.byIcon(Icons.favorite_border)),
    );
    final Offset plus = tester.getCenter(inStrip(find.byIcon(Icons.add)));
    expect((like.dy - plus.dy).abs(), lessThan(4));
    expect(
      tester.getSize(find.byType(TranslucentCoverStrip)).height,
      lessThan(96),
    );
    expect(inStrip(find.textContaining('Long Wiki Source')), findsOneWidget);
  });

  testWidgets('§596 feed info rides inside the translucent box', (
    tester,
  ) async {
    const FeedItem item = FeedItem(
      title: 'Feed 596',
      link: 'https://example.com/feed596',
      summary: 'Feed summary inside the box.',
      tags: ['tag596'],
      feedTitle: 'Example Feed',
      feedUrl: 'https://example.com/feed.xml',
    );
    await tester.pumpWidget(
      wrap(const Scaffold(body: FeedItemCard(item: item))),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(inStrip(find.text('Feed 596')), findsOneWidget);
    expect(inStrip(find.text('Feed summary inside the box.')), findsOneWidget);
    expect(inStrip(find.text('tag596')), findsOneWidget);
  });

  testWidgets('§596 journal and note info inside the box', (tester) async {
    final StudioNote journal = StudioNote(
      id: 596,
      title: 'Journal 596',
      body: 'Journal preview inside.',
      type: StudioNoteType.journal,
      tags: const ['jtag'],
    );
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: JournalEntryCard(note: journal, onTap: () {}),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(inStrip(find.text('Journal 596')), findsOneWidget);
    expect(inStrip(find.text('Journal preview inside.')), findsOneWidget);
    expect(inStrip(find.text('jtag')), findsOneWidget);

    final StudioNote note = StudioNote(
      id: 597,
      title: 'Note 596',
      body: 'Note preview inside.',
    );
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: NoteCard(note: note, onTap: () {}),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(inStrip(find.text('Note 596')), findsOneWidget);
    expect(inStrip(find.text('Note preview inside.')), findsOneWidget);
    expect(find.byType(NoteOptionsButton), findsOneWidget);
  });
}
