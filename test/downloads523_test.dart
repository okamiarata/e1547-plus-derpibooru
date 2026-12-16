import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '_support/environment.dart';
import '_support/harness.dart';

/// §523: Downloads (plain Scaffold via task5 `_page`) ends
/// above the playback bar like AdaptiveScaffold sections
/// (§496): the grid's bottom limit is the top of the bar,
/// so content slides clear above the player instead of
/// ending covered underneath it.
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
    await StudioRepository(database: env.sqlite).recordDownload(
      const StudioDownload(
        category: DownloadCategory.posts,
        title: 'bar-limit.png',
        source: 'example.com',
        url: 'https://example.com/bar-limit.png',
        filePath: 'bar-limit.png',
        metadata: {'status': 'downloaded', 'ext': 'png', 'rating': 's'},
      ),
    );
  });

  tearDownAll(() async {
    playbackBarHeight.value = 0;
    await env.dispose();
  });

  testWidgets('§523 downloads grid ends above the playback bar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    playbackBarHeight.value = 140;
    await tester.pumpWidget(
      env.app(
        const DownloadsPage(initialCategory: DownloadCategory.posts),
        providers: [
          Provider<AppStorage>.value(value: storage),
          ChangeNotifierProvider<RouterDrawerController>.value(
            value: RouterDrawerController(destinations: const []),
          ),
        ],
      ),
    );
    await env.settle(tester, animating: true);
    expect(find.text('bar-limit.png'), findsOneWidget);
    final Rect grid = tester.getRect(find.byType(GridView));
    expect(grid.bottom, lessThanOrEqualTo(800 - 140 - playbackBarGap + 0.5));
    // Bar closes: the grid takes the full height again.
    playbackBarHeight.value = 0;
    await tester.pump();
    final Rect full = tester.getRect(find.byType(GridView));
    expect(full.bottom, greaterThan(grid.bottom + 100));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 2));
  });
}
