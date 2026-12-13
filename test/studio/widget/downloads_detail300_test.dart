import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// §300: tapping a downloaded post opens the downloaded file +
/// original metadata kept in the app — never the foreign link
/// (Okami's DeviantArt download landed on DeviantArt's 404).
/// The original post link is an explicit button inside.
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
        title: 'czu-pony.png',
        source: 'deviantart.com',
        url: 'https://images-wixmp.example.com/czu-pony.png',
        filePath: 'czu-pony.png',
        metadata: {
          'status': 'downloaded',
          'post_id': 123,
          'post_url': 'https://www.deviantart.com/artist/art/czu-pony-123',
          'file_name': 'czu-pony.png',
          'ext': 'png',
          'rating': 's',
          'uploader': 'artist',
          'description': 'Original description kept offline.',
          'sources': ['https://www.deviantart.com/artist/art/czu-pony-123'],
          'tags': {'general': 'pony, original'},
        },
      ),
    );
  });

  tearDownAll(() async {
    await env.dispose();
  });

  testWidgets('§300 post download opens file + metadata, not the link', (
    tester,
  ) async {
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
    expect(find.text('czu-pony.png'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.download));
    await env.settle(tester, animating: true);

    // Offline detail: original metadata, tags, explicit link.
    expect(find.text('Original description kept offline.'), findsOneWidget);
    expect(find.text('pony'), findsOneWidget);
    expect(find.text('original'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText().contains('uploader:'),
      ),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(find.text('Original post'), 200);
    expect(find.text('Original post'), findsOneWidget);
  });
}
