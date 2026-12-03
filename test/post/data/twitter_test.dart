import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../_support/harness.dart';

/// Twitter / X source tests.
///
/// Fixtures in `test/post/data/fixtures/twitter/`:
/// - Six JSON files captured live from FxTwitter v2
///   (`https://api.fxtwitter.com`, 2026-12-03): NASA's profile, its
///   17-status timeline, the photo tweet 2128238571848884457, the
///   video tweet 2127855687975747659, that tweet's thread, and the
///   trends list. Note FxTwitter is flaky (the profile endpoint
///   404s, then 200s, on identical requests) — the fixtures were
///   re-fetched until 200, and the mapping script's live checks
///   retry for the same reason.
/// - Four HTML files hand-built from the instance's own markup
///   (`src/views/tweet.nim`, `src/views/timeline.nim` in the
///   archived zedeus/nitter): a photo search page (with an
///   unavailable item and a "Load more" cursor), a video search
///   page (last page), an empty search, and a bot-challenge page.
///   No live Nitter reads are possible from this machine: every
///   instance challenges the datacenter IP (403), so these
///   fixtures are the only ground truth the search parser is
///   verified against. Real-device testing on a phone is still
///   required (see TWITTER.md).
void main() {
  setUpAll(() async {
    // The Nitter date title is parsed with an English DateFormat
    // (`Dec 2, 2026 · 9:23 PM UTC`).
    await initializeDateFormatting('en_US');
    initializeTestApp();
  });

  // Tweet ids are 64-bit snowflakes: they arrive as strings in the
  // FxTwitter JSON, so parse them here too instead of writing
  // integer literals (which the `avoid_js_rounded_ints` lint flags).
  final int photoTweetId = int.parse('2128238571848884457');
  final int videoTweetId = int.parse('2127855687975747659');
  final int textTweetId = int.parse('2127702304719565160');

  Map<String, dynamic> loadJson(String name) =>
      jsonDecode(
            File('test/post/data/fixtures/twitter/$name').readAsStringSync(),
          )
          as Map<String, dynamic>;

  String loadHtml(String name) =>
      File('test/post/data/fixtures/twitter/$name').readAsStringSync();

  group('FxTwitter status mapping', () {
    test('maps a photo tweet', () {
      final Map<String, dynamic> status =
          loadJson('status-photo.json')['status'] as Map<String, dynamic>;
      final Post post = twitterPostFromStatus(status);
      expect(post.id, photoTweetId);
      expect(post.uploaderName, 'NASA');
      expect(post.uploaderId, 11348282);
      expect(
        post.file,
        'https://pbs.twimg.com/media/HYkFs7FXIAA3AU5.jpg?name=orig',
      );
      expect(
        post.sample,
        'https://pbs.twimg.com/media/HYkFs7FXIAA3AU5.jpg?name=medium',
      );
      expect(
        post.preview,
        'https://pbs.twimg.com/media/HYkFs7FXIAA3AU5.jpg?name=small',
      );
      expect(post.width, 2948);
      expect(post.height, 2321);
      expect(post.ext, 'jpg');
      expect(post.variants, isNull);
      // created_timestamp 1796246590 -> 2026-12-02 21:23:10 UTC.
      expect(post.createdAt, DateTime.utc(2026, 12, 2, 21, 23, 10));
      expect(post.score, 6118);
      expect(post.favCount, 6118);
      expect(post.commentCount, 187);
      expect(post.rating, Rating.s);
      expect(post.description, contains('Our @NASAHubble telescope'));
      expect(post.tags, {'general': <String>[]});
      expect(post.sources, ['https://x.com/NASA/status/2128238571848884457']);
    });

    test('maps a video tweet', () {
      final Map<String, dynamic> status =
          loadJson('status-video.json')['status'] as Map<String, dynamic>;
      final Post post = twitterPostFromStatus(status);
      expect(post.id, videoTweetId);
      expect(post.uploaderName, 'NASA');
      expect(
        post.file,
        'https://video.twimg.com/amplify_video/2127855498821042176/'
        'vid/avc1/1920x1080/NdNoHtQ3V_XAcFUf.mp4?tag=16',
      );
      expect(post.ext, 'mp4');
      expect(post.width, 1920);
      expect(post.height, 1080);
      expect(post.preview, 'https://pbs.twimg.com/media/HYepeBHWsAAgYHz.jpg');
      expect(post.variants, {'1920x1080': post.file});
      expect(post.score, 2481);
      expect(post.commentCount, 170);
    });

    test('maps a text-only tweet with no file', () {
      final List<dynamic> results =
          loadJson('statuses-nasa.json')['results'] as List<dynamic>;
      final Map<String, dynamic> status = results
          .cast<Map<String, dynamic>>()
          .firstWhere((s) => s['id'] == '2127702304719565160');
      final Post post = twitterPostFromStatus(status);
      expect(post.id, textTweetId);
      expect(post.file, isNull);
      expect(post.sample, isNull);
      expect(post.preview, isNull);
      expect(post.description, contains('RT @Space_Station'));
      expect(post.createdAt, DateTime.utc(2026, 12, 1, 9, 52, 14));
    });

    test('maps hashtags to tags and sensitive tweets to rating q', () {
      // Synthetic status in the real shape (no NASA tweet in the
      // fixtures has a hashtag or is sensitive).
      final Map<String, dynamic> status =
          loadJson('status-photo.json')['status'] as Map<String, dynamic>;
      final Post post = twitterPostFromStatus({
        ...status,
        'text': 'A test #Hubble #space #Hubble',
        'possibly_sensitive': true,
      });
      expect(post.tags, {
        'general': ['Hubble', 'space'],
      });
      expect(post.rating, Rating.q);
    });

    test('throws on a status without a numeric id', () {
      expect(
        () => twitterPostFromStatus({'id': 'not-an-id'}),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('FxTwitter profile, thread and trends', () {
    test('maps a profile', () {
      final User user = twitterUserFromProfile(loadJson('profile-nasa.json'));
      expect(user.id, 11348282);
      expect(user.name, 'NASA');
      expect(
        user.avatarUrl,
        'https://pbs.twimg.com/profile_images/1321163587679784960/'
        '0ZxKlEKB_normal.jpg',
      );
      expect(user.about?.bio, contains('Making the seemingly impossible'));
      // Joined date parses from the `created_at` string in local
      // time: compare components, not an absolute instant.
      final DateTime? joined = user.stats?.createdAt;
      expect(joined?.year, 2007);
      expect(joined?.month, 12);
      expect(joined?.day, 19);
      expect(joined?.hour, 20);
      expect(joined?.minute, 20);
      expect(joined?.second, 32);
      expect(user.stats?.levelString, 'NASA');
      expect(user.stats?.postUploadCount, 74606);
      expect(user.stats?.favoriteCount, 17133);
    });

    test('maps a profile from a status author (the timeline fallback)', () {
      final Map<String, dynamic> status =
          loadJson('status-photo.json')['status'] as Map<String, dynamic>;
      final User user = twitterUserFromProfile(
        status['author'] as Map<String, dynamic>,
      );
      expect(user.id, 11348282);
      expect(user.name, 'NASA');
      expect(user.avatarUrl, isNotNull);
    });

    test('maps a thread', () {
      final List<Post> thread = twitterThreadFromJson(
        loadJson('thread-photo.json'),
      );
      expect(thread, hasLength(1));
      expect(thread.first.id, photoTweetId);
    });

    test('maps trends', () {
      final List<TwitterTrend> trends = twitterTrendsFromJson(
        loadJson('trends.json'),
      );
      expect(trends, hasLength(6));
      expect(trends.first.name, 'Huang');
      expect(trends.first.context, 'Politics · Trending');
      expect(trends.map((t) => t.name), contains('Mountain Dew'));
    });
  });

  group('Nitter search pages', () {
    test('maps a photo search page and its cursor', () {
      final (:posts, :nextCursor) = twitterSearchPageFromHtml(
        loadHtml('search-photo.html'),
      );
      // The unavailable item is skipped: one post, not two.
      expect(posts, hasLength(1));
      final Post post = posts.first;
      expect(post.id, photoTweetId);
      expect(post.uploaderName, 'NASA');
      expect(post.uploaderId, 0);
      expect(
        post.file,
        'https://pbs.twimg.com/media/HYkFs7FXIAA3AU5.jpg?name=orig',
      );
      expect(
        post.sample,
        'https://pbs.twimg.com/media/HYkFs7FXIAA3AU5.jpg?name=medium',
      );
      expect(
        post.preview,
        'https://pbs.twimg.com/media/HYkFs7FXIAA3AU5.jpg?name=small',
      );
      expect(post.ext, 'jpg');
      expect(post.tags, {
        'general': ['Hubble'],
      });
      expect(post.score, 6118);
      expect(post.commentCount, 187);
      // The date link's title: `Dec 2, 2026 · 9:23 PM UTC`.
      expect(post.createdAt.year, 2026);
      expect(post.createdAt.month, 12);
      expect(post.createdAt.day, 2);
      expect(post.createdAt.hour, 21);
      expect(post.createdAt.minute, 23);
      expect(
        nextCursor,
        'DAAHCgABHYonIhQ__-sLAAIAAAATMjEyNTM0OTkwNTQwOTQzODEzNggAAwAAAAIAAA',
      );
    });

    test('maps a video search page with no next cursor', () {
      final (:posts, :nextCursor) = twitterSearchPageFromHtml(
        loadHtml('search-video.html'),
      );
      expect(posts, hasLength(1));
      final Post post = posts.first;
      expect(post.id, videoTweetId);
      expect(post.ext, 'mp4');
      expect(
        post.file,
        'https://video.twimg.com/amplify_video/2127855498821042176/'
        'vid/avc1/1920x1080/NdNoHtQ3V_XAcFUf.mp4?tag=16',
      );
      expect(post.preview, 'https://pbs.twimg.com/media/HYepeBHWsAAgYHz.jpg');
      expect(post.variants, {'400x400': post.file});
      expect(post.score, 2481);
      expect(post.commentCount, 170);
      expect(nextCursor, isNull);
    });

    test('maps an empty search page', () {
      final (:posts, :nextCursor) = twitterSearchPageFromHtml(
        loadHtml('search-empty.html'),
      );
      expect(posts, isEmpty);
      expect(nextCursor, isNull);
    });

    test('finds no tweets in a challenge page', () {
      final String html = loadHtml('search-challenge.html');
      expect(isNitterChallengeHtml(html), isTrue);
      final (:posts, :nextCursor) = twitterSearchPageFromHtml(html);
      expect(posts, isEmpty);
      expect(nextCursor, isNull);
    });

    test('does not mistake a results page for a challenge', () {
      expect(isNitterChallengeHtml(loadHtml('search-photo.html')), isFalse);
    });
  });

  group('preview variants', () {
    test('rewrites the pbs.twimg.com name parameter', () {
      const String orig =
          'https://pbs.twimg.com/media/HYkFs7FXIAA3AU5.jpg?name=orig';
      expect(
        twitterPreviewVariantUrl(orig, 'small'),
        'https://pbs.twimg.com/media/HYkFs7FXIAA3AU5.jpg?name=small',
      );
      expect(
        twitterPreviewVariantUrl(orig, 'medium'),
        'https://pbs.twimg.com/media/HYkFs7FXIAA3AU5.jpg?name=medium',
      );
      expect(
        twitterPreviewVariantUrl(orig, 'orig'),
        'https://pbs.twimg.com/media/HYkFs7FXIAA3AU5.jpg?name=orig',
      );
    });

    test('leaves other hosts untouched', () {
      const String thumb = 'https://pbs.twimg.com/media/HYepeBHWsAAgYHz.jpg';
      expect(twitterPreviewVariantUrl(thumb, 'small'), contains('name=small'));
      const String video =
          'https://video.twimg.com/amplify_video/2127855498821042176/'
          'vid/avc1/1920x1080/NdNoHtQ3V_XAcFUf.mp4?tag=16';
      expect(twitterPreviewVariantUrl(video, 'small'), video);
    });
  });

  group('search translation', () {
    test('translates queries to Nitter q and f', () {
      expect(twitterSearchQuery('furry art'), (q: 'furry art', f: 'tweets'));
      expect(twitterSearchQuery('user:NASA furry'), (
        q: 'from:NASA furry',
        f: 'tweets',
      ));
      expect(twitterSearchQuery('furry order:score'), (q: 'furry', f: 'top'));
      expect(twitterSearchQuery('furry order:rank'), (q: 'furry', f: 'top'));
      expect(twitterSearchQuery('furry order:id'), (q: 'furry', f: 'tweets'));
      expect(twitterSearchQuery('furry -cat'), (q: 'furry -cat', f: 'tweets'));
      expect(twitterSearchQuery('cat ~dog ~bird'), (
        q: 'cat (dog OR bird)',
        f: 'tweets',
      ));
      expect(twitterSearchQuery('furry rating:s score:>=20'), (
        q: 'furry',
        f: 'tweets',
      ));
      expect(twitterSearchQuery('#furry @NASA'), (
        q: '#furry @NASA',
        f: 'tweets',
      ));
      // Hot alone has no search terms: the client returns [] for it.
      expect(twitterSearchQuery('order:rank'), (q: '', f: 'top'));
    });

    test('throws on a query over 500 characters', () {
      expect(
        () => twitterSearchQuery('a' * 501),
        throwsA(isA<UnsupportedError>()),
      );
    });
  });

  group('link parser', () {
    test('parses status and profile links', () {
      expect(
        parseTwitterLink('https://x.com/NASA/status/2128238571848884457'),
        (kind: 'status', statusId: photoTweetId, handle: 'NASA'),
      );
      expect(
        parseTwitterLink(
          'https://twitter.com/NASA/status/2128238571848884457?s=20',
        ),
        (kind: 'status', statusId: photoTweetId, handle: 'NASA'),
      );
      expect(parseTwitterLink('https://x.com/i/status/2128238571848884457'), (
        kind: 'status',
        statusId: photoTweetId,
        handle: null,
      ));
      expect(
        parseTwitterLink(
          'https://fxtwitter.com/NASA/status/2128238571848884457',
        ),
        (kind: 'status', statusId: photoTweetId, handle: 'NASA'),
      );
      expect(
        parseTwitterLink(
          'https://x.com/NASA/status/2128238571848884457/photo/1',
        ),
        (kind: 'status', statusId: photoTweetId, handle: 'NASA'),
      );
      expect(parseTwitterLink('https://x.com/NASA'), (
        kind: 'profile',
        statusId: null,
        handle: 'NASA',
      ));
      expect(parseTwitterLink('https://mobile.twitter.com/NASA'), (
        kind: 'profile',
        statusId: null,
        handle: 'NASA',
      ));
    });

    test('rejects non-Twitter and non-status/profile links', () {
      expect(parseTwitterLink('https://x.com/home'), isNull);
      expect(parseTwitterLink('https://x.com'), isNull);
      expect(parseTwitterLink('https://x.com/i/status'), isNull);
      expect(parseTwitterLink('https://e621.net/posts/1'), isNull);
      expect(parseTwitterLink('not a link'), isNull);
    });

    test('builds canonical status and profile URLs', () {
      expect(
        twitterStatusUrl('NASA', photoTweetId),
        'https://x.com/NASA/status/2128238571848884457',
      );
      expect(twitterProfileUrl('NASA'), 'https://x.com/NASA');
    });

    test('resolves nothing without a network call for profile links', () async {
      // A profile link is not a status link: the resolver returns
      // null before any request.
      expect(
        await resolveTwitterStatusLink(Dio(), 'https://x.com/NASA'),
        isNull,
      );
    });
  });

  group('Nitter instance config', () {
    test('normalizes user-typed instances', () {
      expect(
        normalizeTwitterNitterInstance('nitter.jaydenha.uk'),
        'https://nitter.jaydenha.uk',
      );
      expect(
        normalizeTwitterNitterInstance('https://xnologin.com/'),
        'https://xnologin.com',
      );
      expect(
        normalizeTwitterNitterInstance('http://localhost:8080/'),
        'http://localhost:8080',
      );
      expect(normalizeTwitterNitterInstance(''), twitterDefaultNitterInstance);
      expect(
        normalizeTwitterNitterInstance(null),
        twitterDefaultNitterInstance,
      );
      expect(
        normalizeTwitterNitterInstance('not a url'),
        twitterDefaultNitterInstance,
      );
    });

    test('reads the instance from identity headers', () {
      expect(twitterNitterInstance(null), twitterDefaultNitterInstance);
      expect(twitterNitterInstance({}), twitterDefaultNitterInstance);
      expect(
        twitterNitterInstance({
          twitterNitterInstanceHeader: 'https://xnologin.com',
        }),
        'https://xnologin.com',
      );
    });

    test('detects Twitter hosts', () {
      expect(isTwitterHost('https://x.com'), isTrue);
      expect(isTwitterHost('https://twitter.com'), isTrue);
      expect(isTwitterHost('https://www.x.com'), isTrue);
      expect(isTwitterHost('https://e621.net'), isFalse);
      // mobile.twitter.com is a link host, not an identity host.
      expect(isTwitterHost('https://mobile.twitter.com'), isFalse);
    });
  });

  group('PostClient search through a local Nitter instance', () {
    late HttpServer server;
    late PostClient client;

    setUp(() async {
      // A local Nitter stand-in: page 1 is the photo fixture, page 2
      // (cursor present) the video fixture.
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((HttpRequest request) async {
        request.response.headers.contentType = ContentType.html;
        if (request.uri.queryParameters['cursor'] == null) {
          request.response.write(loadHtml('search-photo.html'));
        } else {
          request.response.write(loadHtml('search-video.html'));
        }
        await request.response.close();
      });
      final Identity identity = Identity(
        id: 1,
        host: 'https://x.com',
        username: null,
        headers: {
          twitterNitterInstanceHeader: 'http://127.0.0.1:${server.port}',
        },
      );
      final Dio dio = createDefaultDio(identity);
      client = PostClient(
        dio: dio,
        pools: PoolClient(dio: dio, identity: identity),
        traits: ValueNotifier(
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
      );
    });

    tearDown(() async {
      await server.close(force: true);
      client.dio.close();
    });

    test('searches the instance and walks the cursor', () async {
      final List<Post> page1 = await client.page(query: {'tags': 'furry'});
      expect(page1, hasLength(1));
      expect(page1.first.id, photoTweetId);
      final List<Post> page2 = await client.page(
        page: 2,
        query: {'tags': 'furry'},
      );
      expect(page2, hasLength(1));
      expect(page2.first.id, videoTweetId);
      expect(page2.first.ext, 'mp4');
    });

    test('returns no posts for an empty query', () async {
      expect(await client.page(query: {'tags': ''}), isEmpty);
      expect(await client.page(query: {'tags': 'order:rank'}), isEmpty);
    });

    test('throws a readable error when the instance is down', () async {
      await server.close(force: true);
      expect(
        () => client.page(query: {'tags': 'furry'}),
        throwsA(
          isA<UnsupportedError>().having(
            (e) => e.message,
            'message',
            contains('Nitter instance'),
          ),
        ),
      );
    });
  });
}
