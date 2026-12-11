import 'package:dio/dio.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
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

  displayTest(
    'F-List detail shows character description, profile tags and bookmark',
    (tester) async {
      late final TestEnvironment fenv;
      await tester.runAsync(() async {
        fenv = await TestEnvironment.start(
          host: 'https://www.f-list.net',
          credentials: const Credentials(username: 'tester', password: 'key'),
        );
      });
      addTearDown(fenv.dispose);
      const String html = """
<html><head><title>F-list - Lola</title>
<meta name="csrf-token" content="test-csrf"/></head><body>
<span class="taglabel">Gender</span>: Female<br/>
<span class="taglabel">Orientation</span>: Straight<br/>
<a class="bookmarkadd" id="Character_PageAdd"
   onclick="FList.Character_track('4242');">Bookmark</a>
<div id="tabs-1"><div class='FormattedBlock'>Lola character description.</div></div>
<table><tr>
<td id="Character_FetishlistFave"><h3>Fave</h3>
<a class="Character_Fetish">Drama</a></td>
<td id="Character_FetishlistYes"><h3>Yes</h3>
<a class="Character_Fetish">Drama</a>
<a class="Character_Fetish">Hugs</a></td>
</tr></table>
</body></html>""";
      fenv.client.dio.httpClientAdapter = _FakeAdapter((options) {
        if (options.path.contains('userTrack')) {
          return ResponseBody.fromString(
            '{"error":"","state":"yes","count":1}',
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        }
        return ResponseBody.fromString(
          html,
          200,
          headers: {
            Headers.contentTypeHeader: ['text/html'],
          },
        );
      });
      final Post post =
          samplePost(
            id: 48132980,
            tags: const {
              'artist': ['lola_bunny_fr'],
              'character': ['lola_bunny_fr'],
              'general': ['drama'],
            },
          ).copyWith(
            sources: const ['https://www.f-list.net/c/Lola_Bunny_FR/'],
            uploaderName: 'Lola_Bunny_FR',
            rating: Rating.e,
          );
      await tester.pumpWidget(
        fenv.app(
          Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  DescriptionDisplay(post: post),
                  TagDisplay(post: post),
                ],
              ),
            ),
          ),
          providers: [Provider<AppStorage>.value(value: storage)],
        ),
      );
      await fenv.settle(tester, animating: true);

      expect(find.text('Export character'), findsOneWidget);
      expect(find.text('Bookmark character'), findsOneWidget);
      expect(find.textContaining('Lola character description'), findsOneWidget);
      expect(find.text('Gender'), findsOneWidget);
      expect(find.text('Female'), findsOneWidget);
      expect(find.text('Sexuality'), findsOneWidget);
      expect(find.text('Straight'), findsOneWidget);
      expect(find.text('Yes: Hugs'), findsOneWidget);
      // Existing general drama wins; the kink is not duplicated.
      expect(find.text('Fave: Drama'), findsNothing);
      expect(find.text('drama'), findsOneWidget);

      await tester.tap(find.text('Bookmark character'));
      await fenv.settle(tester, animating: true);
      expect(find.text('Remove bookmark'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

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

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async => handler(options);

  @override
  void close({bool force = false}) {}
}
