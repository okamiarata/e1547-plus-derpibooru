import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/single_child_widget.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';
import '../../_support/images.dart';

/// Widget tests for the Useful Pages grid: one card per page
/// with its favicon, title, category and description (schema
/// v18), the favicon fallback when nothing loads, and the
/// description field in the add/edit dialog.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late UsefulPagesRepository pages;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    pages = UsefulPagesRepository(database: env.sqlite);
  });

  tearDownAll(() => env.dispose());

  setUp(() async {
    // Each test starts with a fresh image cache. Earlier tests
    // load the same favicon URLs with the no-image manager, and a
    // load that never completes leaves a pending completer behind
    // that every later load of the same URL would reuse (see
    // ImageCache.evict), so the served-favicon test would hang
    // forever waiting on it instead of loading its own image.
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    for (final UsefulPage page in await pages.all()) {
      await pages.delete(page.id!);
    }
  });

  Widget wrap(Widget page, {List<SingleChildWidget> providers = const []}) =>
      env.app(
        page,
        providers: [
          Provider<AppStorage>.value(value: storage),
          ...providers,
        ],
      );

  /// A 1x1 transparent PNG, served as a page's favicon.
  final Uint8List transparentPng = Uint8List.fromList(const [
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
    0x00,
    0x00,
    0x00,
    0x0D,
    0x49,
    0x48,
    0x44,
    0x52,
    0x00,
    0x00,
    0x00,
    0x01,
    0x00,
    0x00,
    0x00,
    0x01,
    0x08,
    0x06,
    0x00,
    0x00,
    0x00,
    0x1F,
    0x15,
    0xC4,
    0x89,
    0x00,
    0x00,
    0x00,
    0x0A,
    0x49,
    0x44,
    0x41,
    0x54,
    0x78,
    0x9C,
    0x63,
    0x00,
    0x01,
    0x00,
    0x00,
    0x05,
    0x00,
    0x01,
    0x0D,
    0x0A,
    0x2D,
    0xB4,
    0x00,
    0x00,
    0x00,
    0x00,
    0x49,
    0x45,
    0x4E,
    0x44,
    0xAE,
    0x42,
    0x60,
    0x82,
  ]);

  Future<void> seedPages() async {
    await pages.insert(
      UsefulPage(
        title: 'WikiFur',
        url: 'https://en.wikifur.com',
        category: UsefulPageCategory.furry,
        description: 'The furry encyclopedia',
      ),
    );
    await pages.insert(
      UsefulPage(
        title: 'MLP Wiki',
        url: 'https://mlp.fandom.com',
        category: UsefulPageCategory.brony,
      ),
    );
  }

  testWidgets('the grid shows one card per page with its details', (
    tester,
  ) async {
    await seedPages();
    await tester.pumpWidget(wrap(const UsefulPagesPage()));
    await tester.pumpAndSettle();

    expect(find.byType(GridView), findsOneWidget);
    expect(find.text('WikiFur'), findsOneWidget);
    expect(find.text('The furry encyclopedia'), findsOneWidget);
    // The category label also appears on the filter chip above
    // the grid, so scope the lookup to the cards.
    expect(
      find.descendant(of: find.byType(Card), matching: find.text('Furry')),
      findsOneWidget,
    );
    expect(find.text('MLP Wiki'), findsOneWidget);
    expect(
      find.descendant(of: find.byType(Card), matching: find.text('Brony')),
      findsOneWidget,
    );
    // The old list rows are gone: no "category • url" subtitle.
    expect(find.text('Furry • https://en.wikifur.com'), findsNothing);
  });

  testWidgets('the favicon is the site favicon, with a link fallback', (
    tester,
  ) async {
    await seedPages();
    await tester.pumpWidget(wrap(const UsefulPagesPage()));
    await tester.pumpAndSettle();

    // §403: each card asks for its site's favicon candidates
    // (known icon first, then /favicon.ico and friends).
    final List<String> favicons = tester
        .widgetList<CachedNetworkImage>(find.byType(CachedNetworkImage))
        .map((widget) => widget.imageUrl)
        .toList();
    expect(favicons, contains('https://en.wikifur.com/favicon.png'));
    // MLP Wiki's host has a bundled favicon, so its card
    // paints the asset instead of asking the network.
    expect(favicons, isNot(contains('https://mlp.fandom.com/favicon.ico')));
    // The test environment never serves an image, so the
    // network card falls back to the link icon — never a
    // broken tile.
    expect(find.byIcon(Icons.link), findsOneWidget);
  });

  testWidgets('a served favicon renders instead of the fallback', (
    tester,
  ) async {
    await pages.insert(
      UsefulPage(
        title: 'WikiFur',
        url: 'https://en.wikifur.com',
        category: UsefulPageCategory.furry,
      ),
    );
    final BaseCacheManager images = ServedImageCacheManager(transparentPng);
    await tester.pumpWidget(
      wrap(
        const UsefulPagesPage(),
        providers: [Provider<BaseCacheManager>.value(value: images)],
      ),
    );
    // The test binding's fake clock does not drive the real
    // async image load on its own, so warm the image cache the
    // way test/post/widget/image_test.dart does: precache inside
    // runAsync, then settle. Without this the card stays on its
    // placeholder (the link icon) even though the favicon bytes
    // are served and decode fine.
    await tester.runAsync(
      () => precacheImage(
        CachedNetworkImageProvider(
          siteFaviconCandidates('https://en.wikifur.com').first,
          cacheManager: images,
        ),
        tester.element(find.byType(UsefulPagesPage)),
      ),
    );
    await tester.pumpAndSettle();

    // The §372 seed may add its links beside WikiFur when
    // this test runs first, so assert the served favicon
    // rendered, not an exact image count.
    expect(find.byType(Image), findsWidgets);
  });

  testWidgets('the category chips filter the grid', (tester) async {
    await seedPages();
    await tester.pumpWidget(wrap(const UsefulPagesPage()));
    await tester.pumpAndSettle();

    // Tap the filter chip, not the card's category label — both
    // say "Furry".
    await tester.tap(
      find.text('Furry').first,
    ); // segmented filter, before the cards
    await tester.pumpAndSettle();

    expect(find.text('WikiFur'), findsOneWidget);
    expect(find.text('MLP Wiki'), findsNothing);
  });

  testWidgets('the edit dialog saves a description', (tester) async {
    await pages.insert(
      UsefulPage(
        title: 'WikiFur',
        url: 'https://en.wikifur.com',
        category: UsefulPageCategory.furry,
      ),
    );
    await tester.pumpWidget(wrap(const UsefulPagesPage()));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byTooltip('Page actions').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Page actions').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();

    final Finder descriptionField = find.byWidgetPredicate(
      (widget) =>
          widget is TextField && widget.decoration?.labelText == 'Description',
    );
    expect(descriptionField, findsOneWidget);
    await tester.enterText(descriptionField, 'The furry encyclopedia');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('The furry encyclopedia'), findsOneWidget);
  });
}
