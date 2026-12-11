import 'dart:async';

import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/posts.dart';

/// FurAffinity Pools scan (Okami, 2026-12-09): detail-fetching
/// favorites at FurAffinity pacing can take minutes, so the scan
/// must pause with progress and Continue instead of spinning
/// forever, and failures must end in Try again.
void main() {
  Post favorite(int id) => samplePost(id: id);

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

  testWidgets('scan pauses with pools found, Continue resumes', (tester) async {
    final Completer<Post> hanging = Completer<Post>();
    int detail2Calls = 0;
    await tester.pumpWidget(
      app(
        FurAffinityPoolsPage(
          scanBudget: const Duration(seconds: 2),
          favoritesLoader: (page, token) async =>
              page == 1 ? [favorite(1), favorite(2), favorite(3)] : const [],
          detailLoader: (id, token) async {
            if (id == 1) {
              return samplePost(
                relationships: const Relationships(
                  parentId: null,
                  hasChildren: true,
                  hasActiveChildren: true,
                  children: [2],
                ),
              ).copyWith(description: 'Pool title');
            }
            if (id == 2) {
              detail2Calls++;
              if (detail2Calls == 1) return hanging.future;
            }
            return samplePost(id: id);
          },
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();

    expect(find.text('Pool title'), findsOneWidget);
    expect(find.textContaining('Scan paused'), findsOneWidget);
    expect(find.text('Continue scanning'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    hanging.complete(samplePost(id: 2));
    await tester.tap(find.text('Continue scanning'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Scan complete'), findsOneWidget);
    expect(find.text('Pool title'), findsOneWidget);
  });

  testWidgets('favorites failure ends in Try again, then empty', (
    tester,
  ) async {
    int calls = 0;
    await tester.pumpWidget(
      app(
        FurAffinityPoolsPage(
          favoritesLoader: (page, token) async {
            calls++;
            if (calls == 1) throw UnsupportedError('boom');
            return const [];
          },
          detailLoader: (id, token) async => samplePost(id: id),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Failed to load FurAffinity pools'),
      findsOneWidget,
    );
    expect(find.text('Try again'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(find.textContaining('No pools found'), findsOneWidget);
    expect(find.textContaining('Scan complete'), findsOneWidget);
  });
  testWidgets('folder favorite lists folder pool and prev/next chain pool', (
    tester,
  ) async {
    const FurAffinityFolder folder = FurAffinityFolder(
      id: 104358,
      username: 'trejaan',
      title: 'The Season of Two Fleets',
      url:
          'https://www.furaffinity.net/gallery/trejaan/folder/104358/'
          'The-Season-of-Two-Fleets/',
      count: 120,
    );
    registerFurAffinityFoldersForPost(7, [folder]);
    await tester.pumpWidget(
      app(
        FurAffinityPoolsPage(
          favoritesLoader: (page, token) async =>
              page == 1 ? [favorite(7)] : const [],
          detailLoader: (id, token) async => samplePost(
            id: id,
            relationships: const Relationships(
              parentId: 6,
              hasChildren: true,
              hasActiveChildren: true,
              children: [8],
            ),
          ).copyWith(description: 'Chapter 120'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Both groupings are listed: the folder pool and the
    // prev/next series pool (root page 6, titled from its
    // description). Gating the chain on "no folders" hid the
    // series pool (Okami, 2026-12-11).
    expect(find.text('The Season of Two Fleets'), findsOneWidget);
    expect(find.textContaining('Folder · 120 pages'), findsOneWidget);
    expect(find.text('Chapter 120'), findsOneWidget);
    expect(find.textContaining('2 pools found'), findsOneWidget);
  });

  testWidgets('folder pool reader shows chapters and grid toggle', (
    tester,
  ) async {
    const FurAffinityFolder folder = FurAffinityFolder(
      id: 104358,
      username: 'trejaan',
      title: 'The Season of Two Fleets',
      url:
          'https://www.furaffinity.net/gallery/trejaan/folder/104358/'
          'The-Season-of-Two-Fleets/',
    );
    await tester.pumpWidget(
      app(
        FurAffinityFolderPoolPage(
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
    expect(find.text('Chapter 1'), findsOneWidget);
    expect(find.textContaining('trejaan · 2 pages'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.grid_view));
    await tester.pumpAndSettle();
    expect(find.byType(GridView), findsOneWidget);
  });

  testWidgets('folder pool post swipes to previous and next page', (
    tester,
  ) async {
    const FurAffinityFolder folder = FurAffinityFolder(
      id: 104358,
      username: 'trejaan',
      title: 'The Season of Two Fleets',
      url:
          'https://www.furaffinity.net/gallery/trejaan/folder/104358/'
          'The-Season-of-Two-Fleets/',
    );
    await tester.pumpWidget(
      app(
        FurAffinityFolderPoolPage(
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
    // This harness has no Client above the route (the app always
    // does); PostHistoryConnector reports that per page.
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

  testWidgets('chain pool post swipes to previous and next page', (
    tester,
  ) async {
    Post chainPost(int id, int? next) => samplePost(
      id: id,
      relationships: Relationships(
        parentId: id == 1 ? null : id - 1,
        hasChildren: next != null,
        hasActiveChildren: next != null,
        children: [if (next != null) next],
      ),
    ).copyWith(description: 'Page $id');
    await tester.pumpWidget(
      app(
        SyntheticChainPoolPage(
          title: 'Pool',
          rootId: 1,
          poolKey: 'parent:1',
          loader: (id, token) async => chainPost(id, id < 3 ? id + 1 : null),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Page 2'));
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

  testWidgets('chain pool shows pages progressively, pauses, continues', (
    tester,
  ) async {
    final Completer<Post> hanging = Completer<Post>();
    int secondCalls = 0;
    Post chainPost(int id, int? next) => samplePost(
      id: id,
      relationships: Relationships(
        parentId: id == 1 ? null : id - 1,
        hasChildren: next != null,
        hasActiveChildren: next != null,
        children: [if (next != null) next],
      ),
    ).copyWith(description: 'Page $id');
    await tester.pumpWidget(
      app(
        SyntheticChainPoolPage(
          title: 'Pool',
          rootId: 1,
          poolKey: 'parent:1',
          loadBudget: const Duration(seconds: 2),
          loader: (id, token) async {
            if (id == 2) {
              secondCalls++;
              if (secondCalls == 1) return hanging.future;
            }
            return chainPost(id, id == 1 ? 2 : null);
          },
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('1 page loaded'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(find.textContaining('Pool load paused'), findsOneWidget);
    expect(find.text('Continue loading'), findsOneWidget);
    hanging.complete(chainPost(2, null));
    await tester.tap(find.text('Continue loading'));
    await tester.pumpAndSettle();
    expect(find.textContaining('paused'), findsNothing);
  });

  testWidgets('chain pool failure ends in Try again, not a spinner', (
    tester,
  ) async {
    int calls = 0;
    await tester.pumpWidget(
      app(
        SyntheticChainPoolPage(
          title: 'Pool',
          rootId: 1,
          poolKey: 'parent:1',
          loader: (id, token) async {
            calls++;
            if (calls == 1) throw UnsupportedError('boom');
            return samplePost(id: id).copyWith(description: 'Page 1');
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not load this pool'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not load'), findsNothing);
  });
}
