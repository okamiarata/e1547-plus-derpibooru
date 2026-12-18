import 'dart:async';

import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '_support/environment.dart';
import '_support/harness.dart';

/// §669: liking on Fiction Home must not flicker the whole
/// Home (hexagon, At a glance gone, scroll jump). The like
/// bumps the repository version and reloads counts; the
/// Home refreshes silently in place.
void main() {
  test('§669 Picarto feed parses live channels as cards', () {
    final FeedParseResult result = parsePicartoFeed([
      {
        'name': 'artistone',
        'title': 'Drawing live',
        'thumbnail': 'https://img.example/thumb.jpg',
        'avatar': 'https://img.example/avatar.jpg',
        'adult': false,
      },
      {'name': 'adultchan', 'adult': true},
      {'title': 'no name'},
    ]);
    expect(result.title, 'Picarto');
    expect(result.items, hasLength(2));
    expect(result.items.first.title, 'artistone — Drawing live');
    expect(result.items.first.link, 'https://picarto.tv/artistone');
    expect(result.items.first.kind, FeedItemKind.video);
    expect(result.items.first.imageUrl, 'https://img.example/thumb.jpg');
    expect(result.items.first.authorName, 'artistone');
    expect(result.items.first.nsfw, isFalse);
    expect(result.items.last.nsfw, isTrue);
    expect(isPicartoFeedUrl(picartoFeedUrl), isTrue);
    expect(
      recommendedFeeds.any(
        (r) => r.url == picartoFeedUrl && r.name == 'Picarto',
      ),
      isTrue,
    );
  });

  testWidgets('§669 KeepLastData keeps painting during refresh', (
    tester,
  ) async {
    final Completer<String> first = Completer<String>();
    final Completer<String> second = Completer<String>();
    Widget app(Future<String> future) => MaterialApp(
      home: KeepLastDataFutureBuilder<String>(
        future: future,
        builder: (context, data) => Text(data),
      ),
    );
    await tester.pumpWidget(app(first.future));
    expect(find.byType(HexagonalLoadingIndicator), findsOneWidget);
    first.complete('before');
    await tester.pump();
    expect(find.text('before'), findsOneWidget);
    // Refresh pending: last data stays, no hexagon.
    await tester.pumpWidget(app(second.future));
    await tester.pump();
    expect(find.text('before'), findsOneWidget);
    expect(find.byType(HexagonalLoadingIndicator), findsNothing);
    second.complete('after');
    await tester.pump();
    await tester.pump();
    expect(find.text('after'), findsOneWidget);
  });

  late TestEnvironment env;
  late AppStorage storage;
  late int storyId;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    final CharacterRepository characters = CharacterRepository(
      database: env.sqlite,
    );
    for (int i = 0; i < 8; i++) {
      await characters.insert(StudioCharacter(name: 'Home char $i'));
    }
    storyId = await characters.insertStory(
      CharacterStory(title: 'Scroll like story'),
    );
  });

  tearDownAll(() async => env.dispose());

  testWidgets('§669 Fiction Home like keeps scroll and At a glance', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      env.app(
        const CharactersHomePage(),
        providers: [
          Provider<AppStorage>.value(value: storage),
          ChangeNotifierProvider<RouterDrawerController>.value(
            value: RouterDrawerController(destinations: const []),
          ),
        ],
      ),
    );
    await env.settle(tester, animating: true);
    expect(find.text('At a glance'), findsOneWidget);
    final Finder heart = find.descendant(
      of: find.byWidgetPredicate(
        (w) => w is FictionLikeTile && w.markKey == storyMarkKey(storyId),
      ),
      matching: find.byIcon(Icons.favorite_border),
    );
    await tester.scrollUntilVisible(
      heart,
      300,
      scrollable: find
          .descendant(
            of: find.byKey(const PageStorageKey('fiction-home')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await env.settle(tester, animating: true);
    final ScrollableState scrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    // scrollUntilVisible leaves ballistic motion: wait for
    // a stable offset before measuring, so the like itself
    // is what the assertions judge.
    double last = scrollable.position.pixels;
    for (int i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      final double now = scrollable.position.pixels;
      if ((now - last).abs() < 0.01) break;
      last = now;
    }
    final double offsetBefore = scrollable.position.pixels;
    expect(offsetBefore, greaterThan(0));

    await tester.tap(heart);
    // Mid-refresh frames: no hexagon, Home still painted,
    // scroll untouched.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(HexagonalLoadingIndicator), findsNothing);
    expect(scrollable.position.pixels, closeTo(offsetBefore, 1));

    await env.settle(tester, animating: true);
    expect(find.byType(HexagonalLoadingIndicator), findsNothing);
    expect(scrollable.position.pixels, closeTo(offsetBefore, 1));
    final FeedMark? mark = await StudioRepository(
      database: env.sqlite,
    ).getFeedMark(storyMarkKey(storyId));
    expect(mark?.favorite, isTrue);

    // Unlike in place too.
    final Finder filled = find.descendant(
      of: find.byWidgetPredicate(
        (w) => w is FictionLikeTile && w.markKey == storyMarkKey(storyId),
      ),
      matching: find.byIcon(Icons.favorite),
    );
    await tester.tap(filled.first);
    await tester.pump();
    expect(find.byType(HexagonalLoadingIndicator), findsNothing);
    expect(scrollable.position.pixels, closeTo(offsetBefore, 1));
    await env.settle(tester, animating: true);
    final FeedMark? unmarked = await StudioRepository(
      database: env.sqlite,
    ).getFeedMark(storyMarkKey(storyId));
    expect(unmarked?.favorite ?? false, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 2));
  });
  hanime669Tests();
}

void hanime669Tests() {
  group('§669 Hanime Gallery images', () {
    test('channels URL from tags, page 2', () {
      expect(
        hanimeImagesUrl(tags: 'furry'),
        'https://hanime.tv/browse/images?channels=furry',
      );
      expect(
        hanimeImagesUrl(tags: 'furry maid', page: 2),
        'https://hanime.tv/browse/images?channels=furry%2Cmaid&page=2',
      );
      expect(hanimeImagesUrl(), 'https://hanime.tv/browse/images');
    });

    test('parses image cards, drops logo/dupes, rating explicit', () {
      const String html = '''
<a href="/browse/images/abc"><img src="https://cdn.hanime.tv/images/a.jpg" alt="Furry maid"></a>
<img data-src="https://cdn.hanime.tv/images/b.webp" alt="Second">
<img src="https://cdn.hanime.tv/logo.png" alt="logo">
<img src="https://cdn.hanime.tv/images/a.jpg" alt="dupe">
<img src="https://example.com/x.jpg" alt="foreign">
''';
      final List<Post> posts = hanimePostsFromImagesPage(
        html,
        tags: 'furry',
        host: 'https://hanime.tv',
      );
      expect(posts, hasLength(2));
      expect(posts.first.rating, Rating.e);
      expect(posts.first.description, 'Furry maid');
      expect(posts.first.sources.single, 'https://hanime.tv/browse/images/abc');
      expect(posts.first.tags['general'], contains('furry'));
    });

    test('preset NSFW classified, hidden gate, guest allowed', () {
      expect(isHanimeHost('https://hanime.tv'), isTrue);
      expect(isNsfwClassifiedSourceHost('https://hanime.tv'), isTrue);
      expect(sourceHiddenWhenNsfwOff('https://hanime.tv'), isTrue);
      expect(sourceGuestAllowed('https://hanime.tv'), isTrue);
      expect(sourcePresets.any((p) => p.name == 'Hanime'), isTrue);
    });
  });
}
