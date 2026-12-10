import 'package:e1547/app/app.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';
import '../../_support/posts.dart';

void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late int storyId;

  const String sourceUrl =
      'https://www.deviantart.com/ZarielAi/art/'
      'Nymoras-Club-Prologue-1405462866';

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start(host: 'https://www.deviantart.com');
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    final CharacterRepository repository = CharacterRepository(
      database: env.sqlite,
    );
    // A different imported writing first: Open/Ver must land
    // on the exact story, not merely the newest/first one.
    await repository.insertStory(
      CharacterStory(
        title: 'Other Writing',
        kind: CharacterStoryKind.fanfic,
        source: deviantArtSource,
        sourceUrl: 'https://www.deviantart.com/someone/art/Other-1',
        externalId: '1',
      ),
    );
    storyId = await repository.insertStory(
      CharacterStory(
        title: "Nymora's Club. Prologue",
        kind: CharacterStoryKind.fanfic,
        source: deviantArtSource,
        sourceUrl: sourceUrl,
        externalId: '1405462866',
      ),
    );
  });

  tearDownAll(() => env.dispose());

  Widget wrap(Widget child) => env.app(
    Scaffold(body: SingleChildScrollView(child: child)),
    providers: [
      Provider<AppStorage>.value(value: storage),
      ChangeNotifierProvider<RouterDrawerController>.value(
        value: RouterDrawerController(destinations: const []),
      ),
    ],
  );

  displayTest('imported Gallery writing shows Open under Read', (tester) async {
    final Post post = samplePost(
      id: 1405462866,
      ext: 'txt',
    ).copyWith(sources: const [sourceUrl], uploaderName: 'ZarielAi');
    await tester.pumpWidget(wrap(DescriptionDisplay(post: post)));
    await env.settle(tester, animating: true);

    expect(find.text('Read'), findsOneWidget);
    expect(find.text('Open'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Open')).dy,
      greaterThan(tester.getTopLeft(find.text('Read')).dy),
    );

    await tester.tap(find.text('Open'));
    await env.settle(tester, animating: true);
    expect(find.text("Nymora's Club. Prologue"), findsWidgets);
    expect(find.text('Other Writing'), findsNothing);
    expect(find.byType(StoryDetailPage), findsOneWidget);
    expect(
      tester.widget<StoryDetailPage>(find.byType(StoryDetailPage)).storyId,
      storyId,
    );
  });

  displayTest('imported snackbar Ver opens the exact writing', (tester) async {
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) => FilledButton(
            onPressed: () => showFanficImportedSnackBar(
              messenger: ScaffoldMessenger.of(context),
              navigator: Navigator.of(context),
              storyId: storyId,
            ),
            child: const Text('Show imported'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Show imported'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Writing importado a Fanfics'), findsOneWidget);
    expect(find.text('Ver'), findsOneWidget);
    await tester.tap(find.text('Ver'));
    await env.settle(tester, animating: true);
    expect(find.byType(StoryDetailPage), findsOneWidget);
    expect(
      tester.widget<StoryDetailPage>(find.byType(StoryDetailPage)).storyId,
      storyId,
    );
    expect(find.text("Nymora's Club. Prologue"), findsWidgets);
  });
}
