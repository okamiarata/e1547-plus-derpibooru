import 'dart:io';

import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/posts.dart';

/// Yerf Pools are posts by artist (Okami, 2026-12-09): each
/// artist is a synthetic pool with reader/grid/swipe.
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

  const YerfArtistPool pool = YerfArtistPool(
    slug: 'mincmary',
    name: 'Mary Minch',
  );

  test('artist pool key and gallery total pages parse', () {
    expect(pool.poolKey, 'yerf-artist:mincmary');
    expect(pool.url, 'https://yerf.metafur.org/mincmary');
    expect(
      yerfArtistPoolFromKey('yerf-artist:mincmary', title: 'Mary Minch')?.name,
      'Mary Minch',
    );
    expect(yerfArtistPoolFromKey('yerf-artist:'), isNull);
    final String html = File(
      'test/post/data/fixtures/yerf/artist-mincmary.html',
    ).readAsStringSync();
    final result = yerfListPageFromHtml(html, baseUrl: yerfBaseUrl);
    expect(result.hasNextPage, isTrue);
    expect(result.totalPages, 3);
  });

  testWidgets('artist pool reader shows posts and grid toggle', (tester) async {
    await tester.pumpWidget(
      app(
        YerfArtistPoolPage(
          pool: pool,
          loader: (pool, token) async => (
            pool: pool.copyWith(count: 2),
            posts: [
              samplePost(
                file: 'https://yerf.metafur.org/mincmary/work.gif',
                preview:
                    'https://yerf.metafur.org/thumb/137/180/mincmary/work.gif',
                ext: 'gif',
              ).copyWith(
                sample: 'https://yerf.metafur.org/mincmary/work.gif',
                description: 'Work 1',
              ),
              samplePost(id: 2).copyWith(description: 'Work 2'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Mary Minch'), findsWidgets);
    expect(find.text('Work 1'), findsOneWidget);
    final List<String> imageUrls = tester
        .widgetList<Image>(find.byType(Image))
        .map((image) => (image.image as NetworkImage).url)
        .toList();
    expect(imageUrls, contains('https://yerf.metafur.org/mincmary/work.gif'));
    expect(
      imageUrls,
      isNot(
        contains('https://yerf.metafur.org/thumb/137/180/mincmary/work.gif'),
      ),
    );
    expect(find.byIcon(Icons.play_arrow), findsNothing);
    expect(find.textContaining('2 posts · Open artist'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.grid_view));
    await tester.pumpAndSettle();
    expect(find.byType(GridView), findsOneWidget);
  });

  testWidgets('artist pool post swipes to previous and next', (tester) async {
    await tester.pumpWidget(
      app(
        YerfArtistPoolPage(
          pool: pool,
          loader: (pool, token) async => (
            pool: pool.copyWith(count: 3),
            posts: [
              samplePost(
                file: 'https://yerf.metafur.org/mincmary/work.gif',
                preview:
                    'https://yerf.metafur.org/thumb/137/180/mincmary/work.gif',
                ext: 'gif',
              ).copyWith(
                sample: 'https://yerf.metafur.org/mincmary/work.gif',
                description: 'Work 1',
              ),
              samplePost(id: 2).copyWith(description: 'Work 2'),
              samplePost(id: 3).copyWith(description: 'Work 3'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Work 2'));
    await tester.pumpAndSettle();
    expect(find.byType(PageView), findsOneWidget);
    expect(shownPost(tester), 2);
    while (tester.takeException() != null) {}
    await tester.fling(find.byType(PageView), const Offset(400, 0), 1000);
    await tester.pumpAndSettle();
    expect(shownPost(tester), 1);
    while (tester.takeException() != null) {}
  });
}
