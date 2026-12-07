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
///   Plus a relative-URL video page (round 24: the instance
///   proxies media through relative `/vid/…` and `/pic/…` URLs)
///   and a real search page captured live from the default
///   instance `https://nohup.cz` (`search-nohup-real.html`, fetched
///   2026-12-03 with a browser UA: `GET /search/?q=furry+art&f=tweets`,
///   HTTP 200, 18 timeline-items). No live Nitter reads were
///   possible from this machine before nohup.cz: every other
///   instance challenges the datacenter IP (403), so the hand-built
///   fixtures are the only ground truth the search parser was
///   verified against until then. Real-device testing on a phone is
///   still required (see TWITTER.md).
/// - Three list files (round 24, Twitter lists in Pools): a real
///   list-search page (`lists-search-furry.html`, `GET
///   /search/?q=furry&f=lists` from `https://nohup.cz`, fetched
///   2026-12-04 with a browser UA: HTTP 200, 9 lists), a real
///   list timeline (`list-timeline.html`, `GET
///   /i/lists/1786910973544050847` from `https://nohup.cz`,
///   fetched 2026-12-04: HTTP 200, 101 timeline-items, trimmed to
///   the first 8 + the "Load more" link), and the per-user lists
///   page (`lists-unsupported.html`, `GET /NASA/lists` from
///   `https://nohup.cz`: HTTP 200 with Nitter's "Unsupported
///   feature" page — that route does not exist in Nitter).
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
        // Absolute pbs.twimg.com URLs stay absolute whatever the
        // instance is — the instance only resolves relative URLs.
        'https://nitter.jaydenha.uk',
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
        twitterDefaultNitterInstance,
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
        twitterDefaultNitterInstance,
      );
      expect(posts, isEmpty);
      expect(nextCursor, isNull);
    });

    test('rejects a challenge page as unparseable', () {
      final String html = loadHtml('search-challenge.html');
      expect(isNitterChallengeHtml(html), isTrue);
      expect(
        () => twitterSearchPageFromHtml(html, twitterDefaultNitterInstance),
        throwsFormatException,
      );
    });

    test('does not mistake a results page for a challenge', () {
      expect(isNitterChallengeHtml(loadHtml('search-photo.html')), isFalse);
    });
  });

  group('Nitter relative /pic/ and /vid/ URLs (round 24)', () {
    // Cause: Nitter serves its media through relative proxy URLs
    // (`/pic/orig/…`, `/vid/…`), which the parser used to store
    // verbatim — no host, so the image loader had nowhere to go
    // and search images never loaded. The parser now resolves
    // them against the instance it searched.
    test('resolves a real nohup.cz search page to absolute URLs', () {
      final (:posts, :nextCursor) = twitterSearchPageFromHtml(
        loadHtml('search-nohup-real.html'),
        'https://nohup.cz',
      );
      // The real page has 18 timeline-items, 17 with a photo and
      // one text-only (SYN3RGY_NE, 2128651509747642458).
      expect(posts, hasLength(18));
      final Post first = posts.first;
      // The first item is a retweet: `span.tweet-date a` matches
      // the retweet-date link first, so the id is the retweeter's
      // status (2128654797045944369, RelaxedSodaa), while the
      // author and media are the original tweet's (_Kirichu_,
      // 2128614993092596005). Pre-existing retweet behaviour, not
      // this fix — only the media URLs are asserted here.
      expect(first.id, int.parse('2128654797045944369'));
      expect(first.uploaderName, '_Kirichu_');
      expect(
        first.file,
        'https://nohup.cz/pic/orig/media%2FHYpcDPJXQAAgwgC.jpg',
      );
      // The small variant is exactly Nitter's own <img> src,
      // resolved against the instance; medium is the same shape.
      expect(
        first.preview,
        'https://nohup.cz/pic/media%2FHYpcDPJXQAAgwgC.jpg'
        '%3Fname%3Dsmall%26format%3Dwebp',
      );
      expect(
        first.sample,
        'https://nohup.cz/pic/media%2FHYpcDPJXQAAgwgC.jpg'
        '%3Fname%3Dmedium%26format%3Dwebp',
      );
      expect(first.ext, 'jpg');
      // Every photo post resolves to absolute nohup.cz URLs.
      final Iterable<Post> withPhoto = posts.where((post) => post.file != null);
      expect(withPhoto, hasLength(17));
      for (final Post post in withPhoto) {
        expect(post.file, startsWith('https://nohup.cz/pic/'));
        expect(post.preview, startsWith('https://nohup.cz/pic/'));
        expect(post.sample, startsWith('https://nohup.cz/pic/'));
      }
      // The text-only tweet still parses, with no file.
      final Post textOnly = posts.firstWhere(
        (post) => post.uploaderName == 'SYN3RGY_NE',
      );
      expect(textOnly.file, isNull);
      expect(textOnly.preview, isNull);
      expect(nextCursor, isNotNull);
      expect(nextCursor, startsWith('DAADDAAB'));
    });

    test('resolves relative video URLs against the instance', () {
      final (:posts, :nextCursor) = twitterSearchPageFromHtml(
        loadHtml('search-video-relative.html'),
        'https://nohup.cz',
      );
      expect(posts, hasLength(1));
      final Post post = posts.first;
      expect(post.id, videoTweetId);
      expect(post.ext, 'mp4');
      expect(
        post.file,
        'https://nohup.cz/vid/2127855498821042176/vid/avc1/'
        '1920x1080/NdNoHtQ3V_XAcFUf.mp4?tag=16',
      );
      expect(post.preview, 'https://nohup.cz/pic/media%2FHYepeBHWsAAgYHz.jpg');
      expect(post.variants, {'400x400': post.file});
      expect(nextCursor, isNull);
    });

    test('keeps absolute pbs.twimg.com URLs off the instance', () {
      // The hand-built photo fixture's absolute URLs must not be
      // rewritten to the instance, whatever instance searched.
      final (:posts, :nextCursor) = twitterSearchPageFromHtml(
        loadHtml('search-photo.html'),
        'https://nohup.cz',
      );
      expect(posts, hasLength(1));
      expect(
        posts.first.file,
        'https://pbs.twimg.com/media/HYkFs7FXIAA3AU5.jpg?name=orig',
      );
      expect(
        posts.first.preview,
        'https://pbs.twimg.com/media/HYkFs7FXIAA3AU5.jpg?name=small',
      );
      expect(nextCursor, isNotNull);
    });
  });

  group('Nitter Twitter lists (round 24)', () {
    // Twitter has no comics, so the Pools page lists Twitter
    // lists instead: the list search (`f=lists`) is the discovery
    // surface and a list's timeline (`/i/lists/{id}`) is a
    // standard Nitter timeline parsed with the search parser.
    // Ground truth: real pages fetched fresh from the default
    // instance https://nohup.cz with a browser UA (2026-12-04).
    test('parses a real lists search page', () {
      final (:lists, :nextCursor) = twitterListsFromHtml(
        loadHtml('lists-search-furry.html'),
        'https://nohup.cz',
      );
      expect(lists, hasLength(9));
      final TwitterList first = lists.first;
      expect(first.id, int.parse('1786910973544050847'));
      expect(first.name, 'Furry & Animal Games');
      expect(first.ownerHandle, 'GamingFurever');
      expect(first.ownerName, 'Gaming Furever');
      expect(first.memberCount, 281);
      expect(
        first.description,
        'Developers of games with furry or animal influence.',
      );
      expect(
        first.bannerUrl,
        'https://nohup.cz/pic/list_banner_img%2F1788370341686853634'
        '%2F0qcwb4ZY%3Fformat%3Djpg%26name%3Dorig',
      );
      final TwitterList second = lists[1];
      expect(second.id, int.parse('1547001275497123841'));
      expect(second.name, 'AMAZING furry artists');
      expect(second.ownerHandle, 'Wolfee_y');
      expect(second.memberCount, 72);
      expect(second.description, isNull);
      final TwitterList third = lists[2];
      expect(third.name, 'Furry artists');
      expect(third.ownerHandle, 'Graves_Buckley');
      expect(third.memberCount, 55);
      expect(
        third.description,
        'I might commission these when I get enough money, idk',
      );
      // Two lists in the fixture carry no owner block at all:
      // the handle and display name are null, not an error.
      final TwitterList ownerless = lists[3];
      expect(ownerless.name, '💞🎨 ARTIST I LOVE 🎨💞');
      expect(ownerless.ownerHandle, isNull);
      expect(ownerless.ownerName, isNull);
      expect(ownerless.memberCount, 87);
      expect(ownerless.description, contains('my favorite sonic'));
      expect(lists[4].name, 'Fursuit makers');
      expect(lists[4].ownerHandle, isNull);
      expect(lists[4].memberCount, 119);
      final TwitterList last = lists.last;
      expect(last.id, int.parse('2117262355382014444'));
      expect(last.name, 'fav furry artists(sfw)');
      expect(last.ownerHandle, 'Mc_Starfox');
      expect(last.memberCount, 39);
      // Every banner resolves to an absolute nohup.cz URL, even
      // the ones that are plain media images instead of
      // list_banner_img URLs.
      for (final TwitterList list in lists) {
        expect(list.bannerUrl, startsWith('https://nohup.cz/pic/'));
      }
      expect(
        nextCursor,
        'DAAHCgABHYqEnyf___8LAAIAAAAkV3pBdU1Dd3lNVEUzTWpZeU16VTFNemd5TURFME5EUTBYUT09CAADAAAAAgAA',
      );
    });

    test('parses a list timeline with the search parser', () {
      final (:posts, :nextCursor) = twitterSearchPageFromHtml(
        loadHtml('list-timeline.html'),
        'https://nohup.cz',
      );
      expect(posts, hasLength(8));
      final Post first = posts.first;
      // The first item is a retweet: the id is the retweeter's
      // status (same pre-existing retweet behaviour as the
      // search page — see the nohup.cz search test above).
      expect(first.id, int.parse('2128656665377452122'));
      expect(first.uploaderName, 'x103p');
      expect(first.ext, 'mp4');
      expect(first.file, startsWith('https://nohup.cz/video/'));
      // A text-only tweet in the timeline still parses, with no
      // file.
      expect(posts[1].uploaderName, 'MrAwolf');
      expect(posts[1].file, isNull);
      final Post photo = posts[2];
      expect(photo.id, int.parse('2128655731201359884'));
      expect(photo.uploaderName, 'radtwoob');
      expect(
        photo.file,
        'https://nohup.cz/pic/orig/media%2FHYp68nVaUAATtO0.jpg',
      );
      expect(
        photo.preview,
        'https://nohup.cz/pic/media%2FHYp68nVaUAATtO0.jpg'
        '%3Fname%3Dsmall%26format%3Dwebp',
      );
      expect(
        photo.sample,
        'https://nohup.cz/pic/media%2FHYp68nVaUAATtO0.jpg'
        '%3Fname%3Dmedium%26format%3Dwebp',
      );
      expect(nextCursor, 'DAABCgABHYqEqUf__6cKAAIdiguogddBgggAAwAAAAIAAA');
    });

    test('rejects the unsupported per-user lists page as unparseable', () {
      // `/{handle}/lists` does not exist in Nitter: the instance
      // answers 200 with an "Unsupported feature" overlay, so
      // there is no per-user lists route to implement — the
      // `f=lists` search is the only way to find lists. The page
      // has no timeline markers, so failover treats it as an
      // unparseable instance response.
      final String html = loadHtml('lists-unsupported.html');
      expect(html, contains('Unsupported feature'));
      expect(
        () => twitterListsFromHtml(html, 'https://nohup.cz'),
        throwsFormatException,
      );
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
    test('defaults to nitter.click, capabilities phone-verified', () {
      expect(twitterDefaultNitterInstance, 'https://nitter.click');
      expect(twitterNitterInstanceSuggestions.first, 'https://nitter.click');
      expect(twitterNitterSearchInstances, [
        'https://nitter.click',
        'https://shitter.thepixora.com',
      ]);
      expect(
        twitterNitterProfileOnlyInstances,
        containsAll([
          'https://xitter.cf',
          'https://nitter.netbub.com',
          'https://xnologin.com',
          'https://shi.meowing.de',
        ]),
      );
      expect(twitterNitterDownInstances, [
        'https://nohup.cz',
        'https://nitter.jaydenha.uk',
      ]);
      expect(
        twitterNitterInstanceCapability('https://xnologin.com'),
        'profile only',
      );
      expect(twitterNitterInstanceCapability('https://nohup.cz'), 'down');
    });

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
        twitterRetryDelay: (_) async {},
        twitterNitterInstances: ['http://127.0.0.1:${server.port}'],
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
      // The client threads the instance through to the parser:
      // absolute media URLs survive it untouched.
      expect(
        page1.first.file,
        'https://pbs.twimg.com/media/HYkFs7FXIAA3AU5.jpg?name=orig',
      );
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
          isA<TwitterNitterFailoverException>().having(
            (e) => e.message,
            'message',
            contains('Nitter instances answered'),
          ),
        ),
      );
    });
  });

  group('PoolClient Twitter lists through a local Nitter instance', () {
    late HttpServer server;
    late PoolClient client;

    setUp(() async {
      // A local Nitter stand-in: the list search serves the real
      // lists fixture, a list page the real timeline fixture, and
      // any cursor page the empty search (no more results).
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((HttpRequest request) async {
        request.response.headers.contentType = ContentType.html;
        final String path = request.uri.path;
        final String? cursor = request.uri.queryParameters['cursor'];
        if (path == '/search' && request.uri.queryParameters['f'] == 'lists') {
          request.response.write(
            loadHtml(
              cursor == null ? 'lists-search-furry.html' : 'search-empty.html',
            ),
          );
        } else if (path == '/i/lists/1786910973544050847') {
          request.response.write(
            loadHtml(
              cursor == null ? 'list-timeline.html' : 'search-empty.html',
            ),
          );
        } else {
          request.response.statusCode = HttpStatus.notFound;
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
      client = PoolClient(
        dio: createDefaultDio(identity),
        identity: identity,
        twitterRetryDelay: (_) async {},
        twitterNitterInstances: ['http://127.0.0.1:${server.port}'],
      );
    });

    tearDown(() async {
      await server.close(force: true);
      client.dio.close();
    });

    test('searches lists by name and walks the cursor', () async {
      final (:lists, :nextCursor) = await client.searchTwitterLists(
        query: 'furry',
      );
      expect(lists, hasLength(9));
      expect(lists.first.name, 'Furry & Animal Games');
      expect(lists.first.id, int.parse('1786910973544050847'));
      expect(nextCursor, isNotNull);
      final (lists: more, nextCursor: end) = await client.searchTwitterLists(
        query: 'furry',
        cursor: nextCursor,
      );
      expect(more, isEmpty);
      expect(end, isNull);
    });

    test('returns no lists for an empty query', () async {
      final (:lists, :nextCursor) = await client.searchTwitterLists(
        query: '   ',
      );
      expect(lists, isEmpty);
      expect(nextCursor, isNull);
    });

    test('reads a list timeline and walks its cursor', () async {
      final (:posts, :nextCursor) = await client.twitterListTimeline(
        id: int.parse('1786910973544050847'),
      );
      // 8 tweets in the fixture, one text-only: Gallery list
      // timelines are media-only.
      expect(posts, hasLength(7));
      expect(posts.first.id, int.parse('2128656665377452122'));
      expect(posts.first.uploaderName, 'x103p');
      expect(nextCursor, isNotNull);
      final (posts: more, nextCursor: end) = await client.twitterListTimeline(
        id: int.parse('1786910973544050847'),
        cursor: nextCursor,
      );
      expect(more, isEmpty);
      expect(end, isNull);
    });

    test('throws a readable error when the instance is down', () async {
      await server.close(force: true);
      expect(
        () => client.searchTwitterLists(query: 'furry'),
        throwsA(
          isA<UnsupportedError>().having(
            (e) => e.message,
            'message',
            contains('Nitter instance'),
          ),
        ),
      );
      expect(
        () => client.twitterListTimeline(id: int.parse('1786910973544050847')),
        throwsA(
          isA<UnsupportedError>().having(
            (e) => e.message,
            'message',
            contains('Nitter instance'),
          ),
        ),
      );
    });

    test('refuses lists on a non-Twitter host', () async {
      final PoolClient e621 = PoolClient(
        dio: Dio(),
        identity: const Identity(
          id: 1,
          host: 'https://e621.net',
          username: null,
          headers: null,
        ),
      );
      expect(
        () => e621.searchTwitterLists(query: 'furry'),
        throwsA(
          isA<UnsupportedError>().having(
            (e) => e.message,
            'message',
            contains('only available on Twitter'),
          ),
        ),
      );
      expect(
        () => e621.twitterListTimeline(id: 1),
        throwsA(isA<UnsupportedError>()),
      );
    });
  });

  group('Twitter failover and FxTwitter retry', () {
    Dio fakeDio(
      Future<Response<dynamic>> Function(RequestOptions options) answer,
      List<String> requested,
    ) {
      final Dio dio = Dio(BaseOptions(baseUrl: 'https://x.com'));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) async {
            requested.add(options.uri.toString());
            try {
              handler.resolve(await answer(options));
            } on DioException catch (e) {
              handler.reject(e);
            }
          },
        ),
      );
      return dio;
    }

    Response<dynamic> ok(
      RequestOptions options,
      Object data, {
      Map<String, List<String>>? headers,
    }) => Response(
      requestOptions: options,
      statusCode: 200,
      data: data,
      headers: Headers.fromMap(headers ?? const {}),
    );

    DioException refused(
      RequestOptions options,
      int status, {
      Map<String, List<String>>? headers,
    }) => DioException(
      requestOptions: options,
      response: Response(
        requestOptions: options,
        statusCode: status,
        headers: Headers.fromMap(headers ?? const {}),
      ),
      type: DioExceptionType.badResponse,
    );

    PostClient postClient(Dio dio, List<Duration> delays) {
      const Identity identity = Identity(
        id: 1,
        host: 'https://x.com',
        username: null,
        headers: null,
      );
      return PostClient(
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
        twitterRetryDelay: (delay) async => delays.add(delay),
      );
    }

    test('failover is search-capable only, profile/down excluded', () {
      // A configured profile-only instance is skipped, not
      // counted as a failure or an empty search result.
      expect(twitterNitterFailoverInstances('https://xitter.cf'), [
        'https://nitter.click',
        'https://shitter.thepixora.com',
      ]);
      expect(twitterNitterFailoverInstances('https://nohup.cz'), [
        'https://nitter.click',
        'https://shitter.thepixora.com',
      ]);
      expect(twitterNitterFailoverInstances('https://custom.example'), [
        'https://custom.example',
        'https://nitter.click',
        'https://shitter.thepixora.com',
      ]);
    });

    test('challenge phrases from the phone are detected', () {
      for (final String html in [
        'To defend Nitter from evil bots, click here to continue.',
        'Checking browser',
        "Making sure you're not a bot",
        "Prove You're Human Click the dog's NOSE",
        'Anubis loader',
        'refresh the challenge',
      ]) {
        expect(isNitterChallengeHtml(html), isTrue, reason: html);
      }
    });

    test('first instance 429 fails over and honors Retry-After', () async {
      final List<String> requested = [];
      final List<Duration> delays = [];
      final Dio dio = fakeDio((options) async {
        if (options.uri.host == 'nitter.click') {
          throw refused(
            options,
            429,
            headers: {
              HttpHeaders.retryAfterHeader: ['2'],
            },
          );
        }
        return ok(options, loadHtml('search-photo.html'));
      }, requested);

      final fetched = await fetchTwitterNitter(
        dio: dio,
        configuredInstance: twitterDefaultNitterInstance,
        path: '/search',
        queryParameters: const {'f': 'tweets', 'q': 'furry'},
        delay: (delay) async => delays.add(delay),
        parse: twitterSearchPageFromHtml,
      );

      expect(fetched.instance, 'https://shitter.thepixora.com');
      expect(fetched.value.posts.single.id, photoTweetId);
      expect(delays, [const Duration(seconds: 2)]);
      expect(requested.map((url) => Uri.parse(url).host), [
        'nitter.click',
        'shitter.thepixora.com',
      ]);
      dio.close();
    });

    test('click-to-continue is followed once and cookie kept', () async {
      int searchCalls = 0;
      final List<String> requested = [];
      final Dio dio = fakeDio((options) async {
        if (options.uri.path == '/continue') {
          return ok(
            options,
            '<html>ok</html>',
            headers: {
              HttpHeaders.setCookieHeader: ['shield=abc; Path=/'],
            },
          );
        }
        searchCalls++;
        if (searchCalls == 1) {
          return ok(
            options,
            '<a href="/continue?x=1">To defend Nitter from evil '
            'bots, click here to continue.</a>',
          );
        }
        expect(options.headers[HttpHeaders.cookieHeader], 'shield=abc');
        return ok(options, loadHtml('search-photo.html'));
      }, requested);
      final fetched = await fetchTwitterNitter(
        dio: dio,
        configuredInstance: 'https://nitter.click',
        instances: const ['https://nitter.click'],
        path: '/search',
        queryParameters: const {'f': 'tweets', 'q': 'furry'},
        delay: (_) async {},
        parse: twitterSearchPageFromHtml,
      );
      expect(fetched.value.posts.single.id, photoTweetId);
      expect(twitterNitterCookieHeader('https://nitter.click'), 'shield=abc');
      dio.close();
    });

    test('challenge and unparseable pages fail over', () async {
      final List<String> requested = [];
      final Dio dio = fakeDio((options) async {
        return switch (options.uri.host) {
          'one.example' => ok(options, '<html>Checking your browser</html>'),
          'two.example' => ok(options, '<html>not a timeline</html>'),
          _ => ok(options, loadHtml('search-empty.html')),
        };
      }, requested);

      final fetched = await fetchTwitterNitter(
        dio: dio,
        configuredInstance: 'https://one.example',
        instances: const [
          'https://one.example',
          'https://two.example',
          'https://three.example',
        ],
        path: '/search',
        delay: (_) async {},
        parse: twitterSearchPageFromHtml,
      );

      expect(fetched.instance, 'https://three.example');
      expect(fetched.value.posts, isEmpty);
      expect(requested, hasLength(3));
      dio.close();
    });

    test('all instances failing gives a readable all-failed error', () async {
      final Dio dio = fakeDio((options) async {
        throw refused(options, options.uri.host == 'one.example' ? 429 : 503);
      }, []);

      await expectLater(
        fetchTwitterNitter(
          dio: dio,
          configuredInstance: 'https://one.example',
          instances: const ['https://one.example', 'https://two.example'],
          path: '/search',
          delay: (_) async {},
          parse: twitterSearchPageFromHtml,
        ),
        throwsA(
          isA<TwitterNitterFailoverException>()
              .having((e) => e.attempts, 'attempts', hasLength(2))
              .having(
                (e) => e.message,
                'message',
                allOf(
                  contains('None of the Nitter instances answered'),
                  contains('Tried 2 instances'),
                ),
              ),
        ),
      );
      dio.close();
    });

    test(
      'PostClient search survives a 429 on the configured instance',
      () async {
        final List<String> requested = [];
        final List<Duration> delays = [];
        final Dio dio = fakeDio((options) async {
          if (options.uri.host == 'nitter.click') throw refused(options, 429);
          return ok(options, loadHtml('search-photo.html'));
        }, requested);
        final PostClient client = postClient(dio, delays);

        final List<Post> posts = await client.page(query: {'tags': 'furry'});

        expect(posts.single.id, photoTweetId);
        expect(requested.map((url) => Uri.parse(url).host), [
          'nitter.click',
          'shitter.thepixora.com',
        ]);
        expect(delays, [twitterNitterFailoverDelay]);
        dio.close();
      },
    );

    test('PoolClient list search fails over too', () async {
      final List<Duration> delays = [];
      final Dio dio = fakeDio((options) async {
        if (options.uri.host == 'nitter.click') throw refused(options, 503);
        return ok(options, loadHtml('lists-search-furry.html'));
      }, []);
      const Identity identity = Identity(
        id: 1,
        host: 'https://x.com',
        username: null,
        headers: null,
      );
      final PoolClient client = PoolClient(
        dio: dio,
        identity: identity,
        twitterRetryDelay: (delay) async => delays.add(delay),
      );

      final (:lists, :nextCursor) = await client.searchTwitterLists(
        query: 'furry',
      );

      expect(lists, hasLength(9));
      expect(nextCursor, isNotNull);
      expect(delays, [twitterNitterFailoverDelay]);
      dio.close();
    });

    test('FxTwitter 404 flap retries once, definitive 400 does not', () async {
      int statusCalls = 0;
      final List<Duration> delays = [];
      final Dio dio = fakeDio((options) async {
        statusCalls++;
        if (statusCalls == 1) throw refused(options, 404);
        return ok(options, loadJson('status-photo.json'));
      }, []);
      final PostClient client = postClient(dio, delays);

      final Post post = await client.get(id: photoTweetId);

      expect(post.id, photoTweetId);
      expect(statusCalls, 2);
      expect(delays, [twitterFxRetryDelay]);
      dio.close();

      int badCalls = 0;
      final Dio badDio = fakeDio((options) async {
        badCalls++;
        throw refused(options, 400);
      }, []);
      await expectLater(
        fxTwitterGet(
          badDio,
          '$fxTwitterApiBase/2/status/$photoTweetId',
          delay: (_) async {},
        ),
        throwsA(isA<DioException>()),
      );
      expect(badCalls, 1);
      badDio.close();
    });

    test('empty trends retry once before returning trends', () async {
      int calls = 0;
      final List<Duration> delays = [];
      final Dio dio = fakeDio((options) async {
        calls++;
        return ok(
          options,
          calls == 1 ? {'trends': <dynamic>[]} : loadJson('trends.json'),
        );
      }, []);
      final PostClient client = postClient(dio, delays);

      final List<TwitterTrend> trends = await client.trends();

      expect(trends, hasLength(6));
      expect(calls, 2);
      expect(delays, [twitterFxRetryDelay]);
      dio.close();
    });

    test('empty trends twice return empty after the retry', () async {
      int calls = 0;
      final Dio dio = fakeDio((options) async {
        calls++;
        return ok(options, {'trends': <dynamic>[]});
      }, []);
      final PostClient client = postClient(dio, []);

      expect(await client.trends(), isEmpty);
      expect(calls, 2);
      dio.close();
    });

    test('profile 404 flap retries before timeline fallback', () async {
      int profileCalls = 0;
      final List<Duration> delays = [];
      final Dio dio = fakeDio((options) async {
        if (options.uri.path.endsWith('/statuses')) {
          throw refused(options, 404);
        }
        profileCalls++;
        if (profileCalls == 1) throw refused(options, 404);
        return ok(options, loadJson('profile-nasa.json'));
      }, []);
      const Identity identity = Identity(
        id: 1,
        host: 'https://x.com',
        username: null,
        headers: null,
      );
      final UserClient client = UserClient(
        dio: dio,
        identity: identity,
        twitterRetryDelay: (delay) async => delays.add(delay),
      );

      final User user = await client.getByName(name: 'NASA');

      expect(user.name, 'NASA');
      expect(profileCalls, 2);
      expect(delays, [twitterFxRetryDelay]);
      dio.close();
    });
  });
}
