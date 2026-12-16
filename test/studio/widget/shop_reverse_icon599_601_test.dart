import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// §599 Shop List totally translucent (no opaque bar under
/// the hover), §600 Reverse image search buttons span the
/// full width, §601 Resources + Useful Pages icon from
/// file/URL/post through the shared cover picker.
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

  tearDownAll(() => env.dispose());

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

  testWidgets('§599 shop list actions ride inside the translucent strip', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final StudioRepository repo = StudioRepository(database: env.sqlite);
    final int id = await repo.saveShopList(
      ShopList(
        name: 'owo599',
        scope: 'wishlist',
        hover: NoteImage.file('hover599.png'),
      ),
    );
    await tester.pumpWidget(wrap(const ShopListsPage(scope: 'wishlist')));
    await tester.pump(const Duration(milliseconds: 500));

    // No ExpansionTile row under the hover any more.
    expect(find.byType(ExpansionTile), findsNothing);
    expect(inStrip(find.text('owo599')), findsOneWidget);
    expect(inStrip(find.textContaining('0 items')), findsOneWidget);
    expect(inStrip(find.byTooltip('Edit Shop List')), findsOneWidget);
    expect(
      inStrip(find.byTooltip('Close list (no more items)')),
      findsOneWidget,
    );
    expect(inStrip(find.byTooltip('Delete list')), findsOneWidget);
    expect(inStrip(find.byTooltip('Expand')), findsOneWidget);
    // Cart bubble stays in the corner.
    expect(find.byType(CornerBubbleIcon), findsOneWidget);
    // Collapsed card is just the 16/9 hover — no opaque
    // block below it.
    final Size card = tester.getSize(find.byType(Card).first);
    expect(card.height, closeTo(card.width * 9 / 16, 6));

    // Expand from the strip: items area appears.
    await tester.tap(find.byTooltip('Expand'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Add from Wishlist'), findsOneWidget);

    // Lock from inside the strip still works.
    await tester.tap(find.byTooltip('Close list (no more items)'));
    await tester.pump(const Duration(milliseconds: 500));
    final ShopList saved = (await repo.allShopLists()).firstWhere(
      (l) => l.id == id,
    );
    expect(saved.closed, isTrue);
    expect(saved.hover, isNotNull);
  });

  testWidgets('§600 reverse search buttons span the full width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(const FuzzySearchPage()));
    await tester.pump(const Duration(milliseconds: 300));

    void expectFullWidth(String linkLabel) {
      final double fieldWidth = tester
          .getSize(find.widgetWithText(TextField, 'Image URL'))
          .width;
      final Size byUrl = tester.getSize(find.byType(FilledButton).first);
      final Size byFile = tester.getSize(find.byType(OutlinedButton).first);
      expect(byUrl.width, closeTo(byFile.width, 0.5));
      expect(byUrl.width + byFile.width + 12, closeTo(fieldWidth, 0.5));
      final double urlCenter = tester
          .getCenter(find.byType(FilledButton).first)
          .dx;
      final double fileCenter = tester
          .getCenter(find.byType(OutlinedButton).first)
          .dx;
      final double fieldLeft = tester
          .getTopLeft(find.widgetWithText(TextField, 'Image URL'))
          .dx;
      expect(urlCenter - fieldLeft, closeTo(fieldWidth / 4, 6));
      expect(fileCenter - fieldLeft, closeTo(fieldWidth * 3 / 4, 6));
      // The engine site link spans the width too.
      expect(
        tester.getSize(find.widgetWithText(TextButton, linkLabel)).width,
        closeTo(fieldWidth, 0.5),
      );
    }

    expectFullWidth('fluffle.xyz');
    // Same screen for FuzzySearch (shared buttons).
    await tester.tap(find.text('FuzzySearch'));
    await tester.pump(const Duration(milliseconds: 300));
    expectFullWidth('fuzzysearch.net');
  });

  test('§601 icon codec keeps bare URLs and round-trips files', () {
    expect(encodeNoteImageField(null), '');
    expect(
      encodeNoteImageField(NoteImage.url('https://example.com/i.png')),
      'https://example.com/i.png',
    );
    expect(
      decodeNoteImageField('https://example.com/i.png'),
      NoteImage.url('https://example.com/i.png'),
    );
    final NoteImage file = NoteImage.file('icon601.png');
    expect(decodeNoteImageField(encodeNoteImageField(file)), file);
    final NoteImage post = NoteImage.post('https://derpibooru.org/images/1');
    expect(decodeNoteImageField(encodeNoteImageField(post)), post);
    expect(decodeNoteImageField(''), isNull);
    expect(decodeNoteImageField('{corrupt'), isNull);
    // Pre-§601 resource rows: bare image_url still reads.
    expect(
      const StudioResource(
        title: 'Old',
        imageUrl: 'https://example.com/old.png',
      ).iconImage,
      NoteImage.url('https://example.com/old.png'),
    );
  });

  test('§601 useful page icon persists, clears, survives re-import', () async {
    final UsefulPagesRepository pages = UsefulPagesRepository(
      database: env.sqlite,
    );
    final Task6Repository repo = Task6Repository(database: env.sqlite);
    final int id = await pages.insert(
      UsefulPage(
        title: 'WikiFur601',
        url: 'https://en.wikifur.com',
        icon: NoteImage.file('wikifur601.png'),
      ),
    );
    UsefulPage saved = (await pages.all()).firstWhere((p) => p.id == id);
    expect(saved.icon, NoteImage.file('wikifur601.png'));

    // Re-import without an icon never blanks the chosen one.
    await repo.importUsefulPages([
      UsefulPage(title: 'WikiFur601', url: 'https://en.wikifur.com'),
    ]);
    saved = (await pages.all()).firstWhere((p) => p.id == id);
    expect(saved.icon, NoteImage.file('wikifur601.png'));

    // Removing returns to the automatic favicon.
    await pages.update(saved.copyWith(clearIcon: true));
    saved = (await pages.all()).firstWhere((p) => p.id == id);
    expect(saved.icon, isNull);
    expect(saved.exportImages.single, contains('favicon.ico'));
  });

  testWidgets('§601 resource icon shows and edits through the picker', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final Task6Repository repo = Task6Repository(database: env.sqlite);
    final int id = await repo.saveResource(
      StudioResource(
        kind: ResourceKind.app,
        title: 'IconApp601',
        url: 'https://example.com/app',
        imageUrl: encodeNoteImageField(NoteImage.file('app601.png')),
      ),
    );
    await tester.pumpWidget(wrap(const ResourcesPage()));
    for (
      int i = 0;
      i < 40 &&
          find.widgetWithText(TextField, 'Search resources').evaluate().isEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    await tester.enterText(
      find.widgetWithText(TextField, 'Search resources'),
      'IconApp601',
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('IconApp601'), findsWidgets);
    expect(find.byType(CoverImage), findsWidgets);

    await tester.ensureVisible(find.text('IconApp601').last);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('IconApp601').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(ResourceDetailPage), findsOneWidget);
    expect(find.byType(CoverImage), findsWidgets);

    await tester.tap(find.byTooltip('Edit resource'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(CoverImageField), findsOneWidget);
    expect(find.text('Image / icon'), findsOneWidget);
    // Remove returns to the favicon; saving persists that.
    await tester.ensureVisible(find.text('Remove'));
    await tester.tap(find.text('Remove'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Save'));
    await tester.pump(const Duration(milliseconds: 500));
    final StudioResource saved = (await repo.allResources()).firstWhere(
      (r) => r.id == id,
    );
    expect(saved.iconImage, isNull);
    expect(saved.imageUrl, '');
  });

  testWidgets('§601 useful page icon shows and edits through the picker', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final UsefulPagesRepository pages = UsefulPagesRepository(
      database: env.sqlite,
    );
    await pages.insert(
      UsefulPage(
        title: 'IconPage601',
        url: 'https://example.org/page',
        icon: NoteImage.file('page601.png'),
      ),
    );
    await tester.pumpWidget(wrap(const UsefulPagesPage()));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Search useful sites'),
      'IconPage601',
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('IconPage601'), findsWidgets);
    expect(find.byType(CoverImage), findsWidgets);

    await tester.tap(find.byTooltip('Page actions'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Edit'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Edit page'), findsOneWidget);
    expect(find.byType(CoverImageField), findsOneWidget);
    expect(find.text('Icon'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(milliseconds: 500));
  });
}
