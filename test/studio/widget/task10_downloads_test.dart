import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// Task 10 (§179) widget: Downloads opens already filled from
/// what was downloaded/imported before (saved feed mark +
/// imported fanfic), the Ver notice lands on the exact item,
/// and the info sheet shows the full stored info.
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
    final StudioRepository repo = StudioRepository(database: env.sqlite);
    await repo.setFeedMarkFields(
      'https://example.com/article',
      saved: true,
      content: '<p>offline body</p>',
      title: 'Saved article',
      feedTitle: 'Example feed',
    );
    await importFanfic(
      CharacterRepository(database: env.sqlite),
      const FanficStory(
        externalId: '7',
        title: 'Downloaded fic',
        author: 'Author',
        source: 'fimfiction',
        sourceUrl: 'https://www.fimfiction.net/story/7/fic',
        chapters: [FanficChapterMeta(externalId: '1', title: 'One')],
      ),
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

  testWidgets('§179 Downloads fills itself and Ver lands on the item', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => showDownloadRecordedSnackBar(
                  context,
                  message: 'Downloaded Saved article',
                  category: DownloadCategory.feeds,
                ),
                child: const Text('Download'),
              ),
            ),
          ),
        ),
      ),
    );
    await env.settle(tester, animating: true);
    await tester.tap(find.text('Download'));
    for (int i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Ver'), findsOneWidget);
    await tester.tap(find.text('Ver'));
    await env.settle(tester, animating: true);

    expect(find.text('Downloads'), findsWidgets);
    expect(find.text('Saved article'), findsOneWidget);
    // Fanfics segment carries the imported fic too.
    await tester.ensureVisible(find.text('Fanfics'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Fanfics'));
    await env.settle(tester, animating: true);
    expect(find.text('Downloaded fic'), findsOneWidget);

    // Full info sheet + Open to the exact story.
    await tester.tap(find.byTooltip('Download info'));
    await env.settle(tester, animating: true);
    expect(
      find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText().contains('author: Author'),
      ),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Open'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Open'));
    await env.settle(tester, animating: true);
    expect(find.text('Downloaded fic'), findsWidgets);
    expect(find.text('Update fanfic'), findsOneWidget);
  });
}
