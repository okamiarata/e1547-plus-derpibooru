import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';
import '../../_support/posts.dart';

void main() {
  setUpAll(initializeTestApp);

  late TestEnvironment env;

  setUp(
    () async => env = await TestEnvironment.start(
      credentials: const Credentials(username: 'tester', password: 'key'),
    ),
  );

  tearDown(() {
    PostFavoriteState.instance.clear();
    return env.dispose();
  });

  Future<void> tapOn(WidgetTester tester, Widget child, IconData icon) async {
    await tester.pumpWidget(env.app(Scaffold(body: child)));
    await tester.tap(find.byIcon(icon));
    await env.settle(tester);
  }

  Color? colorOf(WidgetTester tester, IconData icon) =>
      tester.widget<Icon>(find.byIcon(icon)).color;

  displayTest('a failed favorite shows an error and stays off', (tester) async {
    await tapOn(
      tester,
      FavoriteButton(post: samplePost(id: 999999)),
      Icons.favorite_border,
    );

    expect(
      find.text('Failed to add Post #999999 to favorites'),
      findsOneWidget,
    );
    expect(colorOf(tester, Icons.favorite_border), isNot(Colors.pinkAccent));
  });

  displayTest('a failed upvote shows an error and stays off', (tester) async {
    await tapOn(
      tester,
      LikeDisplay(post: samplePost(id: 999999)),
      Icons.arrow_upward,
    );

    expect(find.text('Failed to upvote Post #999999'), findsOneWidget);
    expect(colorOf(tester, Icons.arrow_upward), isNull);
  });

  displayTest('a failed downvote shows an error and stays off', (tester) async {
    await tapOn(
      tester,
      LikeDisplay(post: samplePost(id: 999999)),
      Icons.arrow_downward,
    );

    expect(find.text('Failed to downvote Post #999999'), findsOneWidget);
    expect(colorOf(tester, Icons.arrow_downward), isNull);
  });

  displayTest('a failed feed tile vote shows an error and stays off', (
    tester,
  ) async {
    await tapOn(
      tester,
      ImageCacheSizeProvider.none(
        child: PostFeedTile(post: samplePost(id: 999999)),
      ),
      Icons.arrow_upward,
    );

    expect(find.text('Failed to upvote Post #999999'), findsOneWidget);
    expect(colorOf(tester, Icons.arrow_upward), isNull);
  });

  group('DeviantArt', () {
    setUp(() async {
      await env.dispose();
      env = await TestEnvironment.start(
        credentials: const Credentials(username: 'tester', password: 'key'),
        host: 'https://www.deviantart.com',
      );
    });

    displayTest('a failed favourite shows the specific reason', (tester) async {
      await tapOn(
        tester,
        FavoriteButton(post: samplePost(id: 1405462866, ext: 'txt')),
        Icons.favorite_border,
      );

      expect(
        find.textContaining('Faving on DeviantArt needs sign-in'),
        findsOneWidget,
      );
      expect(
        find.text('Failed to add Post #1405462866 to favorites'),
        findsNothing,
      );
    });
  });

  group('F-List', () {
    setUp(() async {
      await env.dispose();
      env = await TestEnvironment.start(
        credentials: const Credentials(username: 'tester', password: 'key'),
        host: 'https://www.f-list.net',
      );
    });

    displayTest('the heart shows and bookmarks the character', (tester) async {
      final Post post = samplePost(id: 20639812);
      await tester.pumpWidget(
        env.app(
          Scaffold(
            body: Column(
              children: [
                LikeDisplay(post: post),
                FavoriteButton(post: post),
                PostDetailActions(post: post),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(supportsPostFavorite('https://www.f-list.net'), isTrue);
      // LikeDisplay count, FavoriteButton and detail FAB heart,
      // next to the quick-save "+".
      expect(
        find.byIcon(Icons.favorite_border),
        findsNWidgets(3),
      ); // §649 outline until liked
      expect(find.byIcon(Icons.add), findsOneWidget);
    });
  });

  group('Commissions.gg', () {
    setUp(() async {
      await env.dispose();
      env = await TestEnvironment.start(
        credentials: const Credentials(username: 'tester', password: 'key'),
        host: 'https://www.commissions.gg',
      );
    });

    displayTest('incompatible favorites hide every like button', (
      tester,
    ) async {
      final Post post = samplePost(id: 2086828215);
      await tester.pumpWidget(
        env.app(
          Scaffold(
            body: Column(
              children: [
                LikeDisplay(post: post),
                FavoriteButton(post: post),
                PostDetailActions(post: post),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(supportsPostFavorite('https://www.commissions.gg'), isFalse);
      expect(supportsPostFavorite('https://tailspace.com'), isTrue);
      expect(supportsPostFavorite('https://www.wilddream.net'), isTrue);
      // §286 EH/EX heart; §638 Itaku like is real but
      // session-only (guest here: no heart below).
      expect(supportsPostFavorite('https://e-hentai.org'), isTrue);
      expect(supportsPostFavorite('https://exhentai.org'), isTrue);
      expect(supportsPostFavorite('https://itaku.ee'), isTrue);
      expect(find.byIcon(Icons.favorite), findsNothing);
      // The local quick-save "+" is not a server-side like.
      expect(find.byIcon(Icons.add), findsOneWidget);
    });
  });

  group('§653 source/mode switch like state', () {
    displayTest('heart does not carry to another post or account', (
      tester,
    ) async {
      PostFavoriteState.instance.set(
        host: env.client.identity.host,
        username: 'tester',
        postId: 3949965,
        liked: true,
      );
      // Same post id, another account: unknown, not filled.
      expect(
        PostFavoriteState.instance.liked(
          host: env.client.identity.host,
          username: 'someone-else',
          postId: 3949965,
        ),
        isNull,
      );
      await tester.pumpWidget(
        env.app(Scaffold(body: FavoriteButton(post: samplePost(id: 3949965)))),
      );
      await tester.pump();
      expect(find.byIcon(Icons.favorite), findsOneWidget);
      // Switching the tile/detail to another post at the
      // same tree position starts outline from its own
      // state, never the previous filled heart.
      await tester.pumpWidget(
        env.app(Scaffold(body: FavoriteButton(post: samplePost(id: 3949966)))),
      );
      await tester.pump();
      expect(find.byIcon(Icons.favorite), findsNothing);
      expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    });
  });

  group('§653 Philomena', () {
    setUp(() async {
      await env.dispose();
      env = await TestEnvironment.start(
        credentials: const Credentials(username: 'tester', password: 'key'),
        host: 'https://derpibooru.org',
      );
    });

    displayTest('without web session hints, never Failed', (tester) async {
      await tapOn(
        tester,
        FavoriteButton(post: samplePost(id: 3949965)),
        Icons.favorite_border,
      );
      expect(find.textContaining('Sign in on the website'), findsOneWidget);
      expect(
        find.text('Failed to add Post #3949965 to favorites'),
        findsNothing,
      );
      expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    });
  });
}
