import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '_support/environment.dart';
import '_support/harness.dart';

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
        title: 'options.png',
        source: '',
        url: '',
        filePath: 'options.png',
        metadata: {'status': 'downloaded', 'ext': 'png', 'rating': 's'},
      ),
    );
  });

  tearDownAll(() async {
    playbackBarHeight.value = 0;
    await env.dispose();
  });

  testWidgets('§533 downloads options menu and share sheet open', (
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
    expect(find.text('options.png'), findsOneWidget);
    await tester.tap(find.byTooltip('Options'));
    await tester.pumpAndSettle();
    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Delete download'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);
    await tester.tap(find.text('Share').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 2));
  });

  test('§533 post export embeds local image, body complete', () {
    final StudioDownload d = StudioDownload(
      category: DownloadCategory.posts,
      title: 'OwO',
      source: 'e621.net',
      url: 'https://e621.net/posts/1',
      filePath: 'test/_support/environment.dart',
      metadata: const {
        'ext': 'png',
        'description': 'owo uwu',
        'image_url': 'https://static1.e621.net/data/x.jpg',
        'tags': {'general': 'pony, furry'},
        'rating': 's',
      },
    );
    expect(downloadExportImages(d).first, 'test/_support/environment.dart');
    final String body = downloadExportBody(d);
    expect(body, contains('owo uwu'));
    expect(body, contains('pony, furry'));
    expect(body, contains('rating: s'));
    expect(downloadExportTags(d), ['pony', 'furry']);
  });

  test('§584 individual Gallery image export embeds full file', () {
    const StudioDownload d = StudioDownload(
      category: DownloadCategory.posts,
      title: 'owo.png',
      source: 'e621.net',
      url: 'https://static1.e621.net/data/full/owo.png',
      filePath: 'owo.png',
      metadata: {
        'ext': 'png',
        'file_dir': 'content://saf/owo.png',
        'sample_url': 'https://static1.e621.net/data/sample/owo.jpg',
        'image_url': 'https://static1.e621.net/data/preview/owo.jpg',
      },
    );
    expect(
      downloadExportImages(d).first,
      'https://static1.e621.net/data/full/owo.png',
    );
  });

  test('§533 character row body never only species', () {
    const StudioDownload d = StudioDownload(
      category: DownloadCategory.characters,
      title: 'Okami',
      metadata: {'species': 'wolf', 'local_id': 7},
    );
    expect(downloadExportBody(d), contains('species: wolf'));
    expect(downloadExportBody(d), contains('Category: Characters'));
  });

  test('§535 SoFurry page URL is not playable, media file is', () {
    expect(downloadFilePlayable('https://sofurry.com/view/123'), isFalse);
    expect(
      downloadFilePlayable('https://x.sofurryfiles.com/a/song.mp3'),
      isTrue,
    );
    expect(downloadFilePlayable(''), isFalse);
    expect(downloadFilePlayable(null), isFalse);
    expect(downloadFilePlayable('content://media/1'), isTrue);
  });
}
