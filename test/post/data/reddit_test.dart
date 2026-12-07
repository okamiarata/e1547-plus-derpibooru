import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:e1547/app/data/link.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/links.dart';
import 'package:e1547/studio/data/tag_sync.dart';
import 'package:e1547/traits/traits.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/harness.dart';

void main() {
  setUpAll(initializeTestApp);

  Map<String, dynamic> submission({
    String id = '1yd423d',
    bool over18 = true,
    String hint = 'image',
  }) => {
    'id': id,
    'name': 't3_$id',
    'title': 'Moon wolf',
    'selftext': 'A quiet night.',
    'subreddit': 'yiff',
    'author': 'artist_one',
    'score': 42,
    'num_comments': 7,
    'created_utc': 1796570000,
    'over_18': over18,
    'link_flair_text': 'Art Work',
    'permalink': '/r/yiff/comments/$id/moon_wolf/',
    'url': 'https://i.redd.it/clean.jpg',
    'post_hint': hint,
    'thumbnail': 'https://preview.redd.it/thumb.jpg?width=140&s=abc',
    'thumbnail_width': 140,
    'thumbnail_height': 100,
    'preview': {
      'images': [
        {
          'source': {
            'url': 'https://preview.redd.it/clean.jpg?width=2000&amp;s=src',
            'width': 2000,
            'height': 1500,
          },
          'resolutions': [
            {
              'url': 'https://preview.redd.it/clean.jpg?width=320&amp;s=320',
              'width': 320,
              'height': 240,
            },
            {
              'url': 'https://preview.redd.it/clean.jpg?width=1080&amp;s=1080',
              'width': 1080,
              'height': 810,
            },
          ],
          'variants': {
            'obfuscated': {
              'source': {
                'url': 'https://preview.redd.it/clean.jpg?blur=40',
                'width': 1080,
                'height': 810,
              },
            },
            'nsfw': {
              'source': {
                'url': 'https://preview.redd.it/clean.jpg?blur=32',
                'width': 1080,
                'height': 810,
              },
            },
          },
        },
      ],
    },
  };

  Map<String, dynamic> gallery() {
    final Map<String, dynamic> data = submission()
      ..remove('preview')
      ..['url'] = 'https://www.reddit.com/gallery/1yd423d'
      ..['is_gallery'] = true
      ..['gallery_data'] = {
        'items': [
          {'media_id': 'aaa', 'is_deleted': false},
          {'media_id': 'bbb', 'is_deleted': false},
        ],
      }
      ..['media_metadata'] = {
        for (final String mediaId in ['aaa', 'bbb'])
          mediaId: {
            'status': 'valid',
            'e': 'Image',
            's': {
              'u':
                  'https://preview.redd.it/$mediaId.jpg?width=2800&amp;s=clean',
              'x': 2800,
              'y': 3900,
            },
            'p': [
              {
                'u': 'https://preview.redd.it/$mediaId.jpg?width=320&amp;s=p',
                'x': 320,
                'y': 445,
              },
              {
                'u': 'https://preview.redd.it/$mediaId.jpg?width=1080&amp;s=p',
                'x': 1080,
                'y': 1504,
              },
            ],
            'o': [
              {
                'u': 'https://preview.redd.it/$mediaId.jpg?blur=40',
                'x': 1080,
                'y': 1504,
              },
            ],
          },
      };
    return data;
  }

  Map<String, dynamic> listing(
    List<Map<String, dynamic>> posts, {
    String? after,
  }) => {
    'kind': 'Listing',
    'data': {
      'after': after,
      'children': [
        for (final Map<String, dynamic> post in posts)
          {'kind': 't3', 'data': post},
      ],
    },
  };

  group('mapping', () {
    test('NSFW image uses clean source/resolutions, never blur variants', () {
      final Post post = redditPostFromJson(submission())!;
      expect(post.id, redditPostNumericId('1yd423d'));
      expect(post.file, 'https://i.redd.it/clean.jpg');
      expect(post.sample, contains('width=1080'));
      expect(post.preview, contains('width=320'));
      expect(post.file, isNot(contains('blur=')));
      expect(post.sample, isNot(contains('blur=')));
      expect(post.rating, Rating.e);
      expect(post.score, 42);
      expect(post.commentCount, 7);
      expect(post.uploaderName, 'artist_one');
      expect(post.tags['general'], ['yiff', 'r_yiff', 'art_work']);
      expect(post.sources.single, contains('/r/yiff/comments/1yd423d/'));
    });

    test('SFW self and external link posts stay readable', () {
      final Post self = redditPostFromJson(
        submission(over18: false, hint: 'self')
          ..['url'] = 'https://old.reddit.com/r/yiff/comments/1yd423d/'
          ..remove('preview'),
      )!;
      expect(self.rating, Rating.s);
      expect(self.file, isNull);
      expect(self.description, contains('Moon wolf'));

      final Post link = redditPostFromJson(
        submission(over18: false, hint: 'link')
          ..['url'] = 'https://example.com/work',
      )!;
      expect(link.file, contains('preview.redd.it'));
      expect(link.sources, contains('https://example.com/work'));
    });

    test('hosted video uses fallback mp4 and clean poster', () {
      final Post post = redditPostFromJson(
        submission(hint: 'hosted:video')
          ..['url'] = 'https://v.redd.it/abc'
          ..['media'] = {
            'reddit_video': {
              'fallback_url':
                  'https://v.redd.it/abc/CMAF_480.mp4?source=fallback',
              'hls_url': 'https://v.redd.it/abc/HLSPlaylist.m3u8',
              'width': 480,
              'height': 720,
            },
          },
      )!;
      expect(post.file, contains('CMAF_480.mp4'));
      expect(post.ext, 'mp4');
      expect(post.sample, contains('width=1080'));
      expect(post.variants?.values.single, post.file);
    });

    test('gallery pages are children and ignore blurred o entries', () {
      final Post parent = redditPostFromJson(gallery())!;
      final Post child = redditPostFromJson(gallery(), page: 1)!;
      expect(parent.file, contains('aaa.jpg'));
      expect(parent.relationships.children, [
        redditGalleryPagePostId(parent.id, 1),
      ]);
      expect(child.id, redditGalleryPagePostId(parent.id, 1));
      expect(child.file, contains('bbb.jpg'));
      expect(child.file, isNot(contains('blur=')));
      expect(child.relationships.parentId, parent.id);
      expect(redditGalleryPageCount(gallery()), 2);
    });

    test('listing returns posts and after cursor', () {
      final result = redditPostsFromListing(
        listing([submission(), submission(id: 'abc')], after: 't3_abc'),
      );
      expect(result.posts, hasLength(2));
      expect(result.after, 't3_abc');
    });
  });

  group('shared helpers', () {
    test('host, subreddit config, ids and links normalize', () {
      expect(isRedditHost('https://old.reddit.com'), isTrue);
      expect(isRedditHost('https://www.reddit.com'), isTrue);
      expect(normalizeRedditSubreddit('r/furry'), 'furry');
      expect(
        redditConfiguredSubreddit({redditSubredditHeader: 'r/yiff'}),
        'yiff',
      );
      expect(redditBase36Id(redditPostNumericId('1yd423d')!), '1yd423d');
      expect(
        parseRedditLink(
          'https://old.reddit.com/r/yiff/comments/1yd423d/moon/',
        )?.kind,
        'post',
      );
      expect(parseRedditLink('https://redd.it/1yd423d')?.postId, '1yd423d');
      expect(
        parseRedditLink('https://www.reddit.com/user/artist_one')?.username,
        'artist_one',
      );
      expect(
        const RedditLinkParser()
            .parse('https://www.reddit.com/r/yiff/comments/1yd423d/')
            ?.host,
        'https://www.reddit.com',
      );
    });

    test('query translation covers home/search/author/order/rating', () {
      final RedditSearchQuery home = redditSearchQuery(
        '',
        configuredSubreddit: 'furry',
      );
      expect(home.kind, RedditQueryKind.listing);
      expect(home.subreddit, 'furry');
      expect(home.sort, 'hot');

      final RedditSearchQuery search = redditSearchQuery(
        'r/yiff moon_wolf order:top top:week rating:e',
        configuredSubreddit: 'furry',
      );
      expect(search.kind, RedditQueryKind.search);
      expect(search.subreddit, 'yiff');
      expect(search.query, 'moon wolf');
      expect(search.sort, 'top');
      expect(search.time, 'week');
      expect(search.rating, 'e');

      final RedditSearchQuery author = redditSearchQuery(
        'user:artist_one',
        configuredSubreddit: 'furry',
      );
      expect(author.kind, RedditQueryKind.author);
      expect(author.username, 'artist_one');
    });

    test('published/manual/tag links round-trip Reddit', () {
      final parsed = parsePublishedPostUrl(
        'https://old.reddit.com/r/yiff/comments/1yd423d/moon/',
      )!;
      expect(parsed.host, 'reddit.com');
      expect(parsed.postId, redditPostNumericId('1yd423d'));
      expect(
        manualPublishedUrl(
          host: 'https://www.reddit.com',
          postId: parsed.postId!,
        ),
        'https://www.reddit.com/comments/1yd423d/',
      );
      expect(
        parseCharacterPublicationLink(
          'https://www.reddit.com/r/yiff/comments/1yd423d/',
        )?.kind,
        'reddit',
      );
      expect(
        uploaderSearchTag('https://www.reddit.com', 'artist_one'),
        'user:artist_one',
      );
    });

    test('preset and both modes have honest local status', () {
      expect(sourcePresetForHost('https://www.reddit.com')?.name, 'Reddit');
      Identity identity({String? username, Map<String, String>? headers}) =>
          Identity(
            id: 1,
            host: 'https://www.reddit.com',
            username: username,
            headers: headers,
          );
      expect(
        identityStatus(identity(headers: {redditSubredditHeader: 'furry'})),
        IdentityStatus.ok,
      );
      expect(
        identityStatus(identity(username: 'okami')),
        IdentityStatus.warning,
      );
      expect(
        identityStatus(
          identity(
            username: 'okami',
            headers: const {'Cookie': 'reddit_session=secret'},
          ),
        ),
        IdentityStatus.ok,
      );
      expect(
        identityStatusWithAvailability(
          identity(
            username: 'okami',
            headers: const {'Cookie': 'reddit_session=secret'},
          ),
          redditAvailable: false,
        ),
        IdentityStatus.warning,
      );
    });
  });

  group('session and capture proof', () {
    const String oldSignedIn =
        '<span class="user"><a href="https://old.reddit.com/user/okami">'
        ' okami</a></span><form action="/logout" method="post"></form>';
    const String configSignedIn =
        '<script>r.config = {"logged": true, "user": "okami", '
        ' "modhash": "abcdefgh12345678"};</script>';
    const String newSignedIn =
        '<script>{"isLoggedIn": true, "currentUser": '
        ' {"username": "okami"}}</script>';
    const String loginPage =
        '<form id="login-form"><input name="passwd" type="password">'
        ' </form>';
    const String challengePage =
        '<title>Just a moment...</title><div class="challenge-platform">'
        ' </div>';

    test('stored reddit_session proves a session, token_v2 alone does not', () {
      expect(
        hasRedditSession(const {
          'Cookie': 'reddit_session=secret; token_v2=companion',
        }),
        isTrue,
      );
      expect(hasRedditSession(const {'cookie': 'token_v2=companion'}), isFalse);
      expect(hasRedditSession(const {'Cookie': 'reddit_session='}), isFalse);
      expect(hasRedditSession(null), isFalse);
      expect(redditCaptureHasSession(const ['reddit_session']), isTrue);
      expect(redditCaptureHasSession(const ['token_v2']), isFalse);
    });

    test('logged-in username proof covers old, config and new pages', () {
      expect(redditLoggedInUsername(oldSignedIn), 'okami');
      expect(redditLoggedInUsername(configSignedIn), 'okami');
      expect(redditLoggedInUsername(newSignedIn), 'okami');
      expect(redditLoggedInUsername(loginPage), isNull);
      expect(redditLoggedInUsername(challengePage), isNull);
      expect(
        redditLoggedInUsername(
          '<a href="https://www.reddit.com/user/artist_one">artist</a>',
        ),
        isNull,
      );
    });

    test('auto-save requires cookie plus signed-in page proof', () {
      for (final String page in [oldSignedIn, configSignedIn, newSignedIn]) {
        expect(
          redditCaptureShouldAutoSave(
            presentCookieNames: const ['reddit_session', 'token_v2'],
            pageHtml: page,
            pageUrl: 'https://www.reddit.com/',
          ),
          isTrue,
        );
      }
      expect(
        redditCaptureShouldAutoSave(
          presentCookieNames: const ['reddit_session'],
          pageHtml: loginPage,
          pageUrl: 'https://www.reddit.com/login/',
        ),
        isFalse,
      );
      expect(
        redditCaptureShouldAutoSave(
          presentCookieNames: const ['reddit_session'],
          pageHtml: challengePage,
        ),
        isFalse,
      );
      expect(
        redditCaptureShouldAutoSave(
          presentCookieNames: const ['token_v2'],
          pageHtml: oldSignedIn,
        ),
        isFalse,
      );
      expect(
        redditCaptureShouldAutoSave(
          presentCookieNames: const [],
          pageHtml: oldSignedIn,
        ),
        isFalse,
      );
    });

    test('modern sign-in without reddit_session detours to old Reddit', () {
      // token_v2 only + a page proving login: the capture must
      // visit old.reddit.com to mint reddit_session.
      expect(
        redditCaptureNeedsOldReddit(
          presentCookieNames: const ['token_v2'],
          pageHtml: newSignedIn,
          pageUrl: 'https://www.reddit.com/',
        ),
        isTrue,
      );
      expect(
        redditCaptureNeedsOldReddit(
          presentCookieNames: const ['token_v2'],
          pageHtml: '<script>{"isLoggedIn": true}</script>',
          pageUrl: 'https://www.reddit.com/r/furry/',
        ),
        isTrue,
      );
      // Already minted, already on old Reddit, login/challenge
      // pages and guest pages never detour.
      expect(
        redditCaptureNeedsOldReddit(
          presentCookieNames: const ['reddit_session', 'token_v2'],
          pageHtml: newSignedIn,
          pageUrl: 'https://www.reddit.com/',
        ),
        isFalse,
      );
      expect(
        redditCaptureNeedsOldReddit(
          presentCookieNames: const ['token_v2'],
          pageHtml: newSignedIn,
          pageUrl: 'https://old.reddit.com/',
        ),
        isFalse,
      );
      expect(
        redditCaptureNeedsOldReddit(
          presentCookieNames: const ['token_v2'],
          pageHtml: loginPage,
          pageUrl: 'https://www.reddit.com/login/',
        ),
        isFalse,
      );
      expect(
        redditCaptureNeedsOldReddit(
          presentCookieNames: const ['token_v2'],
          pageHtml: challengePage,
          pageUrl: 'https://www.reddit.com/',
        ),
        isFalse,
      );
      expect(
        redditCaptureNeedsOldReddit(
          presentCookieNames: const [],
          pageHtml: newSignedIn,
          pageUrl: 'https://www.reddit.com/',
        ),
        isFalse,
      );
    });

    test('disconnect clears only the session cookies', () {
      expect(
        clearRedditSessionHeaders(const {
          'Cookie': 'reddit_session=secret; token_v2=companion; other=keep',
          redditSubredditHeader: 'furry',
        }),
        {'Cookie': 'other=keep', redditSubredditHeader: 'furry'},
      );
      expect(
        clearRedditSessionHeaders(const {'Cookie': 'reddit_session=secret'}),
        isEmpty,
      );
    });

    test('Set-Cookie refresh only rotates a held session', () {
      expect(
        refreshRedditSessionCookies('reddit_session=old; other=keep', const [
          'reddit_session=new; Path=/; Secure',
          'token_v2=fresh; Path=/',
        ]),
        'reddit_session=new; other=keep; token_v2=fresh',
      );
      // No stored session: an incoming cookie is an anonymous
      // mint, never a rotation.
      expect(
        refreshRedditSessionCookies('other=keep', const [
          'reddit_session=mint; Path=/',
        ]),
        isNull,
      );
      // Empty tombstones never erase the stored session.
      expect(
        refreshRedditSessionCookies('reddit_session=old', const [
          'reddit_session=; Path=/; Max-Age=0',
        ]),
        isNull,
      );
      expect(
        refreshRedditSessionCookies('reddit_session=old', const [
          'unrelated=value; Path=/',
        ]),
        isNull,
      );
    });

    test('response proof gates rotation persistence', () {
      expect(redditResponseProvesSession(path: '/', data: oldSignedIn), isTrue);
      expect(
        redditResponseProvesSession(
          path: '/api/me.json',
          data: const {
            'data': {'name': 'okami'},
          },
        ),
        isTrue,
      );
      // A public listing proves nothing.
      expect(
        redditResponseProvesSession(
          path: '/r/furry/hot.json',
          data: listing([submission()]),
        ),
        isFalse,
      );
      expect(redditResponseProvesSession(path: '/', data: loginPage), isFalse);
    });
  });

  group('client', () {
    PostClient postClient(_FakeAdapter adapter) {
      const Identity identity = Identity(
        id: 1,
        host: 'https://www.reddit.com',
        username: null,
        headers: {redditSubredditHeader: 'furry'},
      );
      return PostClient(
        dio: _dio(adapter),
        pools: PoolClient(dio: _dio(adapter), identity: identity),
        traits: ValueNotifier<Traits>(
          const Traits(
            id: 1,
            userId: null,
            denylist: [],
            homeTags: '',
            avatar: null,
            perPage: null,
          ),
        ),
        identity: identity,
        redditDelay: (_) async {},
      );
    }

    test('home and pagination use after cursor without repeats', () async {
      int calls = 0;
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/r/furry/hot.json',
          (options) {
            calls++;
            return _json(
              calls == 1
                  ? listing([submission(id: 'aaa')], after: 't3_aaa')
                  : listing([submission(id: 'aaa'), submission(id: 'bbb')]),
            );
          },
        ),
      ]);
      final PostClient client = postClient(adapter);
      expect((await client.page()).single.id, redditPostNumericId('aaa'));
      expect(
        (await client.page(page: 2)).single.id,
        redditPostNumericId('bbb'),
      );
      expect(adapter.requests.last.uri.queryParameters['after'], 't3_aaa');
      expect(adapter.requests.first.headers['User-Agent'], redditBrowserUserAgent);
    });

    test('gallery is media-only, text posts stay out of the grid', () async {
      final Map<String, dynamic> textPost = submission(id: 'txt')
        ..remove('preview')
        ..['url'] = 'https://www.reddit.com/r/furry/comments/txt/moon/'
        ..['thumbnail'] = 'self'
        ..['is_self'] = true;
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/r/furry/hot.json',
          (_) => _json(
            listing([textPost, submission(id: 'aaa')], after: 't3_aaa'),
          ),
        ),
      ]);
      final List<Post> posts = await postClient(adapter).page();
      expect(posts.single.id, redditPostNumericId('aaa'));
      expect(posts.single.file, isNotNull);
    });

    test(
      'search is restricted to selected subreddit and rating filters',
      () async {
        final _FakeAdapter adapter = _FakeAdapter([
          (
            (options) => options.uri.path == '/r/yiff/search.json',
            (_) => _json(
              listing([
                submission(id: 'aaa', over18: false),
                submission(id: 'bbb'),
              ]),
            ),
          ),
        ]);
        final List<Post> posts = await postClient(
          adapter,
        ).page(query: {'tags': 'r/yiff moon rating:e'});
        expect(posts.single.id, redditPostNumericId('bbb'));
        final Uri uri = adapter.requests.single.uri;
        expect(uri.queryParameters['q'], 'moon');
        expect(uri.queryParameters['restrict_sr'], '1');
        expect(uri.queryParameters['include_over_18'], 'on');
      },
    );

    test('detail and gallery children fetch comments listing', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/comments/1yd423d.json',
          (_) => _json([
            listing([gallery()]),
            listing([]),
          ]),
        ),
      ]);
      final PostClient client = postClient(adapter);
      final int parentId = redditPostNumericId('1yd423d')!;
      final Post child = await client.get(
        id: redditGalleryPagePostId(parentId, 1),
      );
      expect(child.file, contains('bbb.jpg'));
      final List<Post> children = await client.page(
        query: {'tags': 'parent:1yd423d'},
      );
      expect(children.single.id, redditGalleryPagePostId(parentId, 1));
    });

    test('403 and 429 are readable; 429 retries after short wait', () async {
      final _FakeAdapter blocked = _FakeAdapter([
        ((_) => true, (_) => _html('blocked', status: 403)),
      ]);
      await expectLater(
        postClient(blocked).page(),
        throwsA(isA<RedditBlockedException>()),
      );

      int calls = 0;
      final _FakeAdapter limited = _FakeAdapter([
        (
          (_) => true,
          (_) {
            calls++;
            return calls == 1
                ? _json(
                    {'error': 429},
                    status: 429,
                    headers: {
                      'retry-after': ['1'],
                    },
                  )
                : _json(listing([submission(id: 'aaa')]));
          },
        ),
      ]);
      expect(
        (await postClient(limited).page()).single.id,
        redditPostNumericId('aaa'),
      );
      expect(calls, 2);
    });

    test('stored session cookie and browser agent are applied', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        ((_) => true, (_) => _json(listing([submission(id: 'aaa')]))),
      ]);
      final Dio dio = _dio(
        adapter,
        headers: const {
          'Cookie': 'reddit_session=secret; token_v2=companion',
          'User-Agent': 'Mozilla/5.0 (Linux; Android 14) Chrome/120',
        },
      );
      await redditJsonGet(dio, '/r/furry/hot.json', delay: (_) async {});
      final RequestOptions request = adapter.requests.single;
      expect(
        request.headers['Cookie'],
        'reddit_session=secret; token_v2=companion',
      );
      expect(
        request.headers['User-Agent'],
        'Mozilla/5.0 (Linux; Android 14) Chrome/120',
      );
    });

    test('refused session falls back to guest without the cookie', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.headers['Cookie'] != null,
          (_) => _html('blocked', status: 403),
        ),
        ((_) => true, (_) => _json(listing([submission(id: 'aaa')]))),
      ]);
      final Dio dio = _dio(
        adapter,
        headers: const {'Cookie': 'reddit_session=stale'},
      );
      final Object? json = await redditJsonGet(
        dio,
        '/r/furry/hot.json',
        delay: (_) async {},
      );
      expect(redditPostsFromListing(json).posts.single.id, isNotNull);
      expect(adapter.requests, hasLength(2));
      expect(adapter.requests.first.headers['Cookie'], 'reddit_session=stale');
      expect(adapter.requests.last.headers['Cookie'], isNull);
      expect(adapter.requests.last.headers['User-Agent'], redditBrowserUserAgent);
      expect(adapter.requests.last.extra[redditGuestFallbackExtra], isTrue);
    });

    test('expired session and challenge stay distinguishable', () async {
      // Login page for the session, wall for the guest fallback:
      // the session error surfaces.
      final _FakeAdapter expired = _FakeAdapter([
        (
          (options) => options.headers['Cookie'] != null,
          (_) => _html(
            '<form id="login-form"><input name="passwd"></form>',
            status: 401,
          ),
        ),
        ((_) => true, (_) => _html('blocked', status: 403)),
      ]);
      await expectLater(
        redditJsonGet(
          _dio(expired, headers: const {'Cookie': 'reddit_session=dead'}),
          '/r/furry/hot.json',
          delay: (_) async {},
        ),
        throwsA(isA<RedditSessionExpiredException>()),
      );

      final _FakeAdapter challenged = _FakeAdapter([
        (
          (_) => true,
          (_) => _html(
            '<title>Just a moment...</title>challenge-platform',
            status: 403,
          ),
        ),
      ]);
      await expectLater(
        redditJsonGet(
          _dio(challenged, headers: const {'Cookie': 'reddit_session=secret'}),
          '/r/furry/hot.json',
          delay: (_) async {},
        ),
        throwsA(isA<RedditChallengeException>()),
      );

      // No guest fallback when the caller proves the session.
      final _FakeAdapter proof = _FakeAdapter([
        ((_) => true, (_) => _html('blocked', status: 403)),
      ]);
      await expectLater(
        redditJsonGet(
          _dio(proof, headers: const {'Cookie': 'reddit_session=secret'}),
          '/r/furry/hot.json',
          delay: (_) async {},
          allowGuestFallback: false,
        ),
        throwsA(isA<RedditBlockedException>()),
      );
      expect(proof.requests, hasLength(1));
    });

    test('guest writes and favorites guard before network', () async {
      final _FakeAdapter adapter = _FakeAdapter([]);
      final PostClient client = postClient(adapter);
      expect(() => client.addFavorite(1), throwsUnsupportedError);
      await expectLater(client.favorites(), throwsUnsupportedError);
      expect(
        () => client.vote(id: 1, upvote: true, replace: true),
        throwsUnsupportedError,
      );
      expect(adapter.requests, isEmpty);
    });

    test('fetch by link and user profile/search', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/comments/1yd423d.json',
          (_) => _json([
            listing([submission()]),
            listing([]),
          ]),
        ),
        (
          (options) => options.uri.path == '/user/artist_one/about.json',
          (_) => _json({
            'kind': 't2',
            'data': {
              'name': 'artist_one',
              'icon_img': 'https://styles.redditmedia.com/avatar.png',
              'created_utc': 1700000000,
              'link_karma': 10,
              'comment_karma': 3,
            },
          }),
        ),
        (
          (options) => options.uri.path == '/users/search.json',
          (_) => _json({
            'kind': 'Listing',
            'data': {
              'children': [
                {
                  'kind': 't2',
                  'data': {'name': 'artist_one'},
                },
              ],
            },
          }),
        ),
      ]);
      final Dio dio = _dio(adapter);
      expect(
        (await fetchRedditPostByLink(
          dio,
          'https://redd.it/1yd423d',
          delay: (_) async {},
        ))?.uploaderName,
        'artist_one',
      );
      const Identity identity = Identity(
        id: 1,
        host: 'https://www.reddit.com',
        username: null,
        headers: null,
      );
      final UserClient users = UserClient(dio: dio, identity: identity);
      expect((await users.getByName(name: 'artist_one')).name, 'artist_one');
      expect(
        (await users.page(
          query: {'search[name_matches]': 'artist'},
        )).single.name,
        'artist_one',
      );
    });
  });
}

Dio _dio(_FakeAdapter adapter, {Map<String, dynamic>? headers}) =>
    Dio(BaseOptions(baseUrl: 'https://www.reddit.com', headers: headers))
      ..httpClientAdapter = adapter;

ResponseBody _json(
  Object data, {
  int status = 200,
  Map<String, List<String>> headers = const {},
}) => ResponseBody.fromString(
  jsonEncode(data),
  status,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
    ...headers,
  },
);

ResponseBody _html(String body, {int status = 200}) => ResponseBody.fromString(
  body,
  status,
  headers: {
    Headers.contentTypeHeader: ['text/html'],
  },
);

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handlers);

  final List<
    (bool Function(RequestOptions), ResponseBody Function(RequestOptions))
  >
  handlers;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    for (final handler in handlers) {
      if (handler.$1(options)) return handler.$2(options);
    }
    return _json({'error': 404, 'message': 'not found'}, status: 404);
  }

  @override
  void close({bool force = false}) {}
}
