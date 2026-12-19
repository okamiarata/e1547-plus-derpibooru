import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';
import '../../_support/posts.dart';

void main() {
  setUpAll(initializeTestApp);

  late TestEnvironment env;
  setUp(() async => env = await TestEnvironment.start());
  tearDown(() => env.dispose());

  // §703 (Okami, 2026-12-18 20:39 CST): changing the
  // reading/vision mode again in a MangaDex pool replaced
  // the whole body with "This part could not be shown.
  // Bad state: RenderBox was not laid out:
  // RenderFractionalTranslation". Switching modes while
  // scrolled deep must never crash, in any order.
  displayTest('§703 switching vision mode scrolled deep never crashes', (
    tester,
  ) async {
    final PagingState<int, Post> state = PagingState<int, Post>(
      pages: [
        [
          for (int i = 1; i <= 60; i++)
            samplePost(id: i, width: 100, height: 140),
        ],
      ],
      keys: const [1],
      hasNextPage: false,
    );
    final ScrollController controller = ScrollController();
    final ValueNotifier<PostDisplayType> mode = ValueNotifier(
      PostDisplayType.comic,
    );
    addTearDown(controller.dispose);
    addTearDown(mode.dispose);

    await tester.pumpWidget(
      env.app(
        Scaffold(
          body: TileLayout(
            child: ValueListenableBuilder<PostDisplayType>(
              valueListenable: mode,
              builder: (context, value, _) => CustomScrollView(
                controller: controller,
                slivers: [
                  SliverPadding(
                    padding: defaultActionListPadding,
                    sliver: switch (value) {
                      PostDisplayType.grid => PostGridSliver(
                        state: state,
                        fetchNextPage: () {},
                      ),
                      PostDisplayType.comic => PostComicSliver(
                        state: state,
                        fetchNextPage: () {},
                      ),
                      PostDisplayType.lateral => PostLateralSliver(
                        state: state,
                        fetchNextPage: () {},
                      ),
                      PostDisplayType.timeline => PostTimelineSliver(
                        state: state,
                        fetchNextPage: () {},
                      ),
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    for (final PostDisplayType next in [
      PostDisplayType.grid,
      PostDisplayType.lateral,
      PostDisplayType.comic,
      PostDisplayType.grid,
      PostDisplayType.comic,
      PostDisplayType.lateral,
      PostDisplayType.grid,
    ]) {
      // Scroll deep in the current mode first, like reading
      // far into the pool before switching.
      if (controller.hasClients && controller.position.maxScrollExtent > 1000) {
        controller.jumpTo(controller.position.maxScrollExtent * 0.8);
        await tester.pump();
      }
      mode.value = next;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.takeException(),
        isNull,
        reason: 'switching to $next crashed',
      );
      expect(find.byType(PostImageTile), findsWidgets);
    }
  });

  // §703 (Okami, 2026-12-18 20:41 CST): sideways repeated
  // the manga cover on every chapter; grid was correct.
  // Reader tiles resolve the chapter first page too.
  displayTest('§703 sideways chapter tile shows first page, not cover', (
    tester,
  ) async {
    env.client.dio.httpClientAdapter = _AtHome703();
    final Post chapter = mangaDexPostFromChapter(
      {
        'id': 'chapter-703',
        'attributes': {
          'volume': '18',
          'chapter': '1',
          'title': 'Start',
          'translatedLanguage': 'en',
          'pages': 12,
          'publishAt': '2026-12-03T10:00:00+00:00',
        },
        'relationships': <dynamic>[],
      },
      manga: {
        'id': 'manga-703',
        'attributes': {
          'title': {'en': 'Beastars'},
          'availableTranslatedLanguages': ['en'],
          'contentRating': 'safe',
        },
        'relationships': [
          {
            'type': 'cover_art',
            'attributes': {'fileName': 'cover.jpg'},
          },
        ],
      },
      preferredLanguage: 'en',
    )!;
    expect(chapter.preview, contains('uploads.mangadex.org/covers/'));

    await tester.pumpWidget(
      env.app(
        Scaffold(
          body: SizedBox(
            width: 400,
            height: 600,
            child: PostComicTile(post: chapter, keepAlive: true),
          ),
        ),
      ),
    );
    await tester.pump();
    // §682 settle timer, then the at-home answer lands
    // (rate limiter + dio complete in real async).
    await tester.pump(const Duration(milliseconds: 500));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 600)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // The display post (first page) is what the image
    // widget paints; PostImageTile.post stays the chapter.
    final PostImageWidget image = tester.widget(find.byType(PostImageWidget));
    expect(image.post.file, 'https://node.example/data-saver/hash703/1s.jpg');
    expect(image.post.file, isNot(contains('/covers/')));
    expect(tester.takeException(), isNull);
  });

  // §703 (Okami, 2026-12-18 20:42-20:46 CST): pools held
  // chapters, not pages, and only the first volume was in
  // reach. Manga title = folder, volumes = subfolders,
  // chapters = pools of pages, reusing Creator/Fiction
  // Comics nesting (MangaDex and ToonKotsu).
  test('§703 manga folder groups every volume, chapters are pools', () {
    Post chapter(String id, String? volume, String number) =>
        mangaDexPostFromChapter(
          {
            'id': id,
            'attributes': {
              'volume': volume,
              'chapter': number,
              'translatedLanguage': 'en',
              'pages': 10,
              'publishAt': '2026-12-03T10:00:00+00:00',
            },
            'relationships': <dynamic>[],
          },
          manga: {
            'id': 'manga-703',
            'attributes': {
              'title': {'en': 'Beastars'},
              'availableTranslatedLanguages': ['en'],
              'contentRating': 'safe',
            },
            'relationships': [
              {
                'type': 'cover_art',
                'attributes': {'fileName': 'cover.jpg'},
              },
            ],
          },
          preferredLanguage: 'en',
        )!;

    final List<Post> chapters = [
      chapter('ch-150', '18', '150'),
      chapter('ch-1', '1', '1'),
      chapter('ch-8', '2', '8'),
      chapter('ch-2', '1', '2'),
      chapter('ch-oneshot', null, '0'),
    ];
    final volumes = mangaVolumeFolders(chapters);
    expect(volumes.map((v) => v.title), [
      'Volume 1',
      'Volume 2',
      'Volume 18',
      'No volume',
    ]);
    expect(volumes.first.children.length, 2);
    expect(
      volumes.expand((v) => v.children).length,
      chapters.length,
      reason: 'every chapter of every volume is in the folder',
    );

    // Chapter pool first, manga folder pool second; the
    // chapter pool ref resolves to pages, not chapters.
    final Post first = chapters[1];
    expect(first.pools!.first, mangaDexChapterPoolId('ch-1'));
    expect(first.pools!.last, mangaDexPoolId('manga-703', 'en'));
    expect(
      mangaDexRefForId(mangaDexChapterPoolId('ch-1'))?.kind,
      'chapterPool',
    );
    expect(first.relationships.children.length, 9);
  });

  // §703 (Okami, 2026-12-18 20:49 CST): MangaDex session
  // confirmer never lit. Its login token lives in Web
  // Storage, which the §701 presets never probed/saved;
  // account reads are Bearer, not cookie.
  test('§703 MangaDex confirmer proof + bearer token', () {
    const String token = 'eyJhbGciOiJIUzI1NiJ9.payload.signature-703';
    expect(
      customHostCaptureSessionReady(
        cookies: const {},
        pageHtml: '<html><body>Beastars</body></html>',
        pageUrl: 'https://mangadex.org/',
        host: 'https://mangadex.org',
        webStorage: const {'auth._token.local': token},
      ),
      isTrue,
    );
    expect(
      customHostCaptureSessionReady(
        cookies: const {},
        pageHtml: '<html><body>Beastars</body></html>',
        pageUrl: 'https://mangadex.org/',
        host: 'https://mangadex.org',
      ),
      isFalse,
      reason: 'guest storage/cookies never light the check',
    );
    final Map<String, String> headers = {
      customHostWebStorageSessionHeader: jsonEncode({
        'auth._refresh_token.local': 'refresh-token-value-703-padding',
        'auth._token.local': token,
      }),
    };
    expect(mangaDexBearerToken(headers), token);
    expect(mangaDexBearerToken(const {}), isNull);
  });

  // §703 (Okami, 2026-12-18 20:51 CST): Pawchive popup
  // ads (AliExpress) hijacked the sign-in page.
  test('§703 capture navigation stays on the source host', () {
    bool allowed(String target, String url) =>
        captureHostNavigationAllowed(target, Uri.parse(url));
    expect(allowed('https://pawchive.pw', 'https://pawchive.pw/login'), isTrue);
    expect(
      allowed('https://pawchive.pw', 'https://www.aliexpress.com/item/1'),
      isFalse,
    );
    expect(
      allowed('https://pawchive.pw', 'https://ads.example.net/pop'),
      isFalse,
    );
    // Subdomain auth + identity-provider round-trips pass.
    expect(
      allowed('https://mangadex.org', 'https://auth.mangadex.org/login'),
      isTrue,
    );
    expect(
      allowed(
        'https://mangadex.org',
        'https://accounts.google.com/o/oauth2/auth',
      ),
      isTrue,
    );
    expect(allowed('https://pixiv.net', 'https://accounts.pixiv.net/'), isTrue);
    expect(allowed('https://pawchive.pw', 'intent://scan'), isFalse);
    // §703 (20:55 CST): Rule34 error came from anthro.art
    // origin; Kurosearch Account is its real page host
    // and must pass, anthro.art popups must not.
    expect(
      allowed('https://rule34.xxx', 'https://kurosearch.com/account#api-key'),
      isTrue,
    );
    expect(allowed('https://rule34.xxx', 'https://anthro.art/p/1'), isFalse);
  });

  // §703 (20:56 CST): Rule34 with ID/API session, like
  // errored from anthro origin. A Kurosearch-host
  // identity is Rule34 itself (local favourite heart),
  // never another source's path.
  test('§703 Kurosearch identity is Rule34, favourite local', () {
    expect(isRule34Host('https://kurosearch.com'), isTrue);
    expect(isRule34Host('https://rule34.xxx'), isTrue);
    expect(isRule34Host('https://anthro.art'), isFalse);
    expect(supportsPostFavorite('https://kurosearch.com'), isTrue);
    expect(supportsPostFavorite('https://anthro.art'), isFalse);
    // §703 20:57 CST: Favourites entry in the menu.
    expect(sourceHasFavouritesSection('https://kurosearch.com'), isTrue);
    expect(sourceHasFavouritesSection('https://rule34.xxx'), isTrue);
    expect(sourceHasFavouritesSection('https://anthro.art'), isFalse);
  });
}

class _AtHome703 implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    jsonEncode({
      'baseUrl': 'https://node.example',
      'chapter': {
        'hash': 'hash703',
        'data': ['1.jpg', '2.jpg'],
        'dataSaver': ['1s.jpg', '2s.jpg'],
      },
    }),
    200,
    headers: {
      Headers.contentTypeHeader: ['application/json'],
    },
  );

  @override
  void close({bool force = false}) {}
}
