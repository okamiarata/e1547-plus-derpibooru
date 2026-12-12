import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';

import '../../_support/images.dart';
import '../../_support/posts.dart';

/// SoFurry folders are synthetic pools (Okami, 2026-12-09):
/// reader/grid with swipe, titled by folder name.
void main() {
  late Settings settings;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'comicViewMode.v1': 'vertical'});
    settings = await Settings.getInstance();
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({'comicViewMode.v1': 'vertical'});
  });

  Widget app(Widget child) => MaterialApp(
    home: MultiProvider(
      providers: [
        Provider<Settings>.value(value: settings),
        Provider<BaseCacheManager>.value(value: const NoImageCacheManager()),
      ],
      child: Scaffold(body: child),
    ),
  );

  const SoFurryFolderPool folder = SoFurryFolderPool(
    id: 'dePdxN9e',
    username: 'magwrites',
    title: 'Emily Shaw',
    url: 'https://sofurry.com/u/magwrites/gallery?folder=dePdxN9e',
  );

  testWidgets('folder pool reader shows chapters and grid toggle', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        SoFurryFolderPoolPage(
          folder: folder,
          loader: (folder, token) async => (
            folder: folder.copyWith(count: 2),
            posts: [
              samplePost(
                file: 'https://example.com/1.jpg',
                preview: 'https://example.com/1.jpg',
              ).copyWith(description: 'Chapter 1'),
              samplePost(
                id: 2,
                file: 'https://example.com/2.jpg',
                preview: 'https://example.com/2.jpg',
              ).copyWith(description: 'Chapter 2'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Emily Shaw'), findsWidgets);
    expect(find.textContaining('Chapter 1'), findsOneWidget);
    expect(find.textContaining('magwrites · 2 pages'), findsOneWidget);
    // §99/§110: reading modes live in the book button menu in
    // the top bar, next to About — no thick segmented bar.
    expect(find.byIcon(Icons.auto_stories), findsOneWidget);
    expect(find.byIcon(Icons.info_outline), findsOneWidget);
    expect(
      tester.getTopLeft(find.byIcon(Icons.auto_stories)).dx <
          tester.getTopLeft(find.byIcon(Icons.info_outline)).dx,
      isTrue,
    );
    expect(find.byType(SegmentedButton<ComicViewMode>), findsNothing);
    expect(find.text('Read down'), findsNothing);
    expect(find.text('Sideways'), findsNothing);
    await tester.tap(find.byIcon(Icons.auto_stories));
    await tester.pumpAndSettle();
    expect(find.text('Grid'), findsOneWidget);
    expect(find.text('Read down'), findsOneWidget);
    expect(find.text('Sideways'), findsOneWidget);
    await tester.tap(find.text('Grid'));
    await tester.pumpAndSettle();
    expect(find.byType(GridView), findsOneWidget);
  });

  testWidgets('pools page lists detected artist pools and pools '
      'found scanning likes, not only own folders', (tester) async {
    // Detected earlier on a post detail (Okami, 2026-12-11:
    // "Carnal Beast" by undeadkitty13), own folders empty.
    registerSoFurryFoldersForPost(692552556, const [
      SoFurryFolderPool(
        id: 'carnal1',
        username: 'undeadkitty13',
        title: 'Carnal Beast',
        url:
            'https://sofurry.com/u/undeadkitty13/gallery'
            '?folder=carnal1',
      ),
    ]);
    await tester.pumpWidget(
      app(
        SoFurryFoldersPage(
          username: 'okamiarata',
          ownFoldersLoader: (_) async => const [],
          likesLoader: (page, _) async =>
              page == 1 ? [samplePost(id: 424242)] : const [],
          galleryLoader: (_, _) async => const [],
          detailLoader: (id, _) async {
            registerSoFurryFoldersForPost(id, const [
              SoFurryFolderPool(
                id: 'liked1',
                username: 'someartist',
                title: 'Liked Series',
                url:
                    'https://sofurry.com/u/someartist/gallery'
                    '?folder=liked1',
                count: 12,
              ),
            ]);
            return samplePost(id: id);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Carnal Beast'), findsOneWidget);
    expect(find.textContaining('undeadkitty13'), findsOneWidget);
    expect(find.text('Liked Series'), findsOneWidget);
    expect(find.textContaining('someartist'), findsOneWidget);
    expect(find.text('No folders yet'), findsNothing);
    expect(find.textContaining('Scan complete'), findsOneWidget);
  });

  testWidgets('folder pool post swipes to previous and next page', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        SoFurryFolderPoolPage(
          folder: folder,
          loader: (folder, token) async => (
            folder: folder.copyWith(count: 3),
            posts: [
              samplePost(
                file: 'https://example.com/1.jpg',
                preview: 'https://example.com/1.jpg',
              ).copyWith(description: 'Chapter 1'),
              samplePost(
                id: 2,
                file: 'https://example.com/2.jpg',
                preview: 'https://example.com/2.jpg',
              ).copyWith(description: 'Chapter 2'),
              samplePost(
                id: 3,
                file: 'https://example.com/3.jpg',
                preview: 'https://example.com/3.jpg',
              ).copyWith(description: 'Chapter 3'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Chapter 1'));
    await tester.pumpAndSettle();
    expect(find.byType(PageView), findsOneWidget);
    expect(shownPost(tester), 1);
    while (tester.takeException() != null) {}
    await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
    await tester.pumpAndSettle();
    expect(shownPost(tester), 2);
    while (tester.takeException() != null) {}
    await tester.fling(find.byType(PageView), const Offset(400, 0), 1000);
    await tester.pumpAndSettle();
    expect(shownPost(tester), 1);
    while (tester.takeException() != null) {}
    await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
    await tester.pumpAndSettle();
    expect(shownPost(tester), 2);
    while (tester.takeException() != null) {}
  });
}
