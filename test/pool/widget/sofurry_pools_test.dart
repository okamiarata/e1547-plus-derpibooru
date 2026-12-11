import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/posts.dart';

/// SoFurry folders are synthetic pools (Okami, 2026-12-09):
/// reader/grid with swipe, titled by folder name.
void main() {
  late Settings settings;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    settings = await Settings.getInstance();
  });

  Widget app(Widget child) => MaterialApp(
    home: Provider<Settings>.value(
      value: settings,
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
              samplePost().copyWith(description: 'Chapter 1'),
              samplePost(id: 2).copyWith(description: 'Chapter 2'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Emily Shaw'), findsWidgets);
    expect(find.text('Chapter 1'), findsOneWidget);
    expect(find.textContaining('magwrites · 2 pages'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.grid_view));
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
              samplePost().copyWith(description: 'Chapter 1'),
              samplePost(id: 2).copyWith(description: 'Chapter 2'),
              samplePost(id: 3).copyWith(description: 'Chapter 3'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chapter 2'));
    await tester.pumpAndSettle();
    expect(find.byType(PageView), findsOneWidget);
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
