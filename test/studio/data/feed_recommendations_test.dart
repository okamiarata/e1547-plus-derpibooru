import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Feed recommendations data tests (Part A): the fixed list
/// carries every verified feed with its preset category, the
/// excluded sources stay out, and the resolver URL builders
/// turn a name or a page URL into the right feed URL.
void main() {
  group('recommendedFeeds — the fixed list', () {
    test('every verified feed is present with its URL and category', () {
      final Map<String, (String, FeedCategory)> expected = {
        'Furry Refuge': (
          'https://kill-the-newsletter.com/feeds/3j2ds69kgk1j5q55omb4.xml',
          FeedCategory.news,
        ),
        'Equestria Daily': (
          'https://www.equestriadaily.com/feeds/posts/default',
          FeedCategory.news,
        ),
        'PonyLatino': (
          'https://www.ponylatino.com/feeds/posts/default',
          FeedCategory.news,
        ),
        'Furry Times': ('https://furrytimes.net/feed/', FeedCategory.news),
        'InFurNation': ('https://www.infurnation.com/feed/', FeedCategory.news),
        'Global Furry Television': (
          'https://globalfurrytv.news.blog/feed/',
          FeedCategory.news,
        ),
        'Flayrah': ('https://www.flayrah.com/rss.xml', FeedCategory.news),
        'The Furrest': (
          'https://bsky.app/profile/furrest.net/rss',
          FeedCategory.music,
        ),
        'Canterlot Comics': (
          'https://www.canterlotcomics.com/news/rss',
          FeedCategory.news,
        ),
        'Equestria Gaming': (
          'https://www.equestriagaming.net/feeds/posts/default',
          FeedCategory.games,
        ),
        'Furry Writers\u2019 Guild': (
          'https://furrywritersguild.com/feed/',
          FeedCategory.community,
        ),
        'FurryKink': ('https://furrykink.com/feed/', FeedCategory.community),
        'PonyvilleFM News': ('https://ponyvillefm.com/news', FeedCategory.news),
        'Horse Music Herald': (
          'https://horsemusicherald.com/feed/',
          FeedCategory.music,
        ),
        'Newgrounds Weekly Top 10': (
          'https://www.newgrounds.com/feeds/weeklytop10.rss',
          FeedCategory.general,
        ),
        'Newgrounds Site News': (
          'https://www.newgrounds.com/feeds/sitenews.rss',
          FeedCategory.news,
        ),
        'Newgrounds Daily Top 5': (
          'https://www.newgrounds.com/feeds/dailytop5.rss',
          FeedCategory.general,
        ),
        'Newgrounds Latest Submissions': (
          'https://www.newgrounds.com/feeds/latestsubmissions.rss',
          FeedCategory.general,
        ),
        'Newgrounds Weekly Audio Top 5': (
          'https://www.newgrounds.com/feeds/weeklyaudiotop5.rss',
          FeedCategory.music,
        ),
      };
      expect(recommendedFeeds.length, expected.length);
      for (final FeedRecommendation recommendation in recommendedFeeds) {
        final (String, FeedCategory)? wanted = expected[recommendation.name];
        expect(wanted, isNotNull, reason: recommendation.name);
        expect(recommendation.url, wanted!.$1);
        expect(recommendation.category, wanted.$2);
      }
    });

    test('topics organize Recommended (§112)', () {
      final Map<String, FeedTopic> topics = {
        for (final r in recommendedFeeds) r.name: r.topic,
      };
      expect(topics['Furry Refuge'], FeedTopic.furry);
      expect(topics['Flayrah'], FeedTopic.furry);
      expect(topics['Equestria Daily'], FeedTopic.brony);
      expect(topics['PonyLatino'], FeedTopic.brony);
      expect(topics['Canterlot Comics'], FeedTopic.brony);
      expect(topics['PonyvilleFM News'], FeedTopic.brony);
      expect(topics['Newgrounds Weekly Top 10'], FeedTopic.general);
      expect(topics['Newgrounds Site News'], FeedTopic.general);
      expect(topics['Newgrounds Weekly Audio Top 5'], FeedTopic.general);
      expect(topics['FurryKink'], FeedTopic.furry);
    });

    test('§307 FurryKink is the NSFW-marked recommendation', () {
      final FeedRecommendation kink = recommendedFeeds.singleWhere(
        (recommendation) => recommendation.name == 'FurryKink',
      );
      expect(kink.nsfw, isTrue);
      expect(recommendedFeeds.where((r) => r.nsfw).map((r) => r.name), [
        'FurryKink',
      ]);
    });

    test('no erroring feed card is offered; working ones stay', () {
      final kinds = feedResolverRecommendations.map((r) => r.kind).toSet();
      expect(kinds, isNot(contains(FeedResolverKind.reddit)));
      expect(kinds, isNot(contains(FeedResolverKind.instagram)));
      expect(kinds, isNot(contains(FeedResolverKind.patreon)));
      expect(kinds, isNot(contains(FeedResolverKind.internetArchive)));
      // Verified working on device 2026-12-11: these stay.
      expect(kinds, contains(FeedResolverKind.telegram));
      expect(kinds, contains(FeedResolverKind.youTube));
      expect(kinds, contains(FeedResolverKind.spotify));
      expect(kinds, contains(FeedResolverKind.soundCloud));
      expect(
        recommendedFeeds.map((r) => r.name),
        isNot(contains('Dogpatch Press')),
      );
    });

    test('no excluded source is present', () {
      final List<String> urls = recommendedFeeds
          .map((recommendation) => recommendation.url)
          .toList();
      // xxxfurryyiff (dead since May 2019 + NSFW), FurryFurry.cn
      // and FurryGuides (no RSS at all), Bandcamp and Reddit
      // via OpenRSS (empty / frozen — see the blacklist file).
      for (final String banned in [
        'xxxfurryyiff',
        'furryfurry.cn',
        'furryguides',
        'bandcamp',
        'reddit',
        'openrss',
      ]) {
        expect(
          urls.any((url) => url.contains(banned)),
          isFalse,
          reason: banned,
        );
      }
    });

    test('Horse Music Herald carries its May-2026 hiatus note', () {
      final FeedRecommendation herald = recommendedFeeds.singleWhere(
        (recommendation) => recommendation.name == 'Horse Music Herald',
      );
      expect(herald.note, contains('May 2026'));
      expect(herald.note, contains('hiatus'));
      expect(herald.note, contains('YouTube'));
    });

    test('Global Furry Television carries its recency note', () {
      final FeedRecommendation gftv = recommendedFeeds.singleWhere(
        (recommendation) => recommendation.name == 'Global Furry Television',
      );
      expect(gftv.note, contains('WordPress RSS'));
      expect(gftv.note, contains('Aug 2026'));
    });

    test('Canterlot Comics cover comes from the article', () {
      final FeedRecommendation canterlot = recommendedFeeds.singleWhere(
        (recommendation) => recommendation.name == 'Canterlot Comics',
      );
      expect(canterlot.note, contains('comic page'));
    });

    test('Equestria Gaming carries its last-post date', () {
      final FeedRecommendation gaming = recommendedFeeds.singleWhere(
        (recommendation) => recommendation.name == 'Equestria Gaming',
      );
      expect(gaming.note, contains('12 Nov 2026'));
    });
  });

  group('feedResolverRecommendations — the resolver cards', () {
    test('all resolvers are present', () {
      expect(feedResolverRecommendations.map((resolver) => resolver.kind), [
        FeedResolverKind.telegram,
        FeedResolverKind.youTube,
        FeedResolverKind.tumblr,
        FeedResolverKind.spotify,
        FeedResolverKind.soundCloud,
        FeedResolverKind.pinterest,
      ]);
    });

    test('the Spotify card says there is no in-app playback', () {
      final FeedResolverRecommendation spotify = feedResolverRecommendations
          .singleWhere((resolver) => resolver.kind == FeedResolverKind.spotify);
      expect(spotify.note, contains('no in-app playback'));
      expect(spotify.note, contains('Podcasts only'));
      expect(spotify.category, FeedCategory.music);
    });

    test('the SoundCloud card promises playable audio', () {
      final FeedResolverRecommendation soundCloud = feedResolverRecommendations
          .singleWhere(
            (resolver) => resolver.kind == FeedResolverKind.soundCloud,
          );
      expect(soundCloud.description, contains('playable audio'));
      expect(soundCloud.category, FeedCategory.music);
    });

    test('the Pinterest card states its limits, no preset (§206)', () {
      final FeedResolverRecommendation pinterest = feedResolverRecommendations
          .singleWhere(
            (resolver) => resolver.kind == FeedResolverKind.pinterest,
          );
      expect(pinterest.name, 'Pinterest board / profile');
      expect(pinterest.description, contains('public Pinterest board'));
      expect(pinterest.note, contains('Public boards only'));
      expect(pinterest.note, contains('does not document'));
      expect(pinterest.note, contains('may'));
      // No preset board: the user supplies the link.
      expect(
        recommendedFeeds.map((r) => r.url),
        isNot(anyElement(contains('pinterest'))),
      );
    });

    test('the YouTube card subscribes as Videos', () {
      final FeedResolverRecommendation youTube = feedResolverRecommendations
          .singleWhere((resolver) => resolver.kind == FeedResolverKind.youTube);
      expect(youTube.category, FeedCategory.videos);
    });
  });

  group('resolver URL builders', () {
    test('instagramFeedUrl takes a name, @name or profile URL', () {
      expect(
        instagramFeedUrl('nasa'),
        'https://openrss.org/feed/www.instagram.com/nasa',
      );
      expect(
        instagramFeedUrl('@nasa'),
        'https://openrss.org/feed/www.instagram.com/nasa',
      );
      expect(
        instagramFeedUrl('https://www.instagram.com/nasa/'),
        'https://openrss.org/feed/www.instagram.com/nasa',
      );
      expect(instagramFeedUrl('  '), isNull);
    });

    test('tumblrFeedUrl prefers the native /rss', () {
      expect(tumblrFeedUrl('staff'), 'https://staff.tumblr.com/rss');
      expect(
        tumblrFeedUrl('https://staff.tumblr.com/'),
        'https://staff.tumblr.com/rss',
      );
      expect(
        tumblrFeedUrl('https://staff.tumblr.com/rss'),
        'https://staff.tumblr.com/rss',
      );
      expect(tumblrFeedUrl('https://example.com/staff'), isNull);
      expect(tumblrFeedUrl(''), isNull);
    });

    test('patreonFeedUrl prepends openrss.org to the creator page', () {
      expect(
        patreonFeedUrl('radiowarnerd'),
        'https://openrss.org/www.patreon.com/radiowarnerd',
      );
      expect(
        patreonFeedUrl('https://www.patreon.com/radiowarnerd'),
        'https://openrss.org/www.patreon.com/radiowarnerd',
      );
      expect(
        patreonFeedUrl('https://www.patreon.com/cw/radiowarnerd/posts'),
        'https://openrss.org/www.patreon.com/cw/radiowarnerd/posts',
      );
      expect(patreonFeedUrl('https://example.com/x'), isNull);
      expect(patreonFeedUrl(''), isNull);
    });

    test('internetArchiveFeedUrl takes a @member or profile URL', () {
      expect(
        internetArchiveFeedUrl('@chrisfreeland27'),
        'https://archive.org/advancedsearch.php?q=uploader%3A%40chrisfreeland27'
        '&fl%5B%5D=identifier&fl%5B%5D=title'
        '&fl%5B%5D=description&fl%5B%5D=publicdate'
        '&sort%5B%5D=addeddate+desc&rows=50&page=1&output=rss',
      );
      expect(
        internetArchiveFeedUrl('chrisfreeland27'),
        'https://archive.org/advancedsearch.php?q=uploader%3A%40chrisfreeland27'
        '&fl%5B%5D=identifier&fl%5B%5D=title'
        '&fl%5B%5D=description&fl%5B%5D=publicdate'
        '&sort%5B%5D=addeddate+desc&rows=50&page=1&output=rss',
      );
      expect(
        internetArchiveFeedUrl('https://archive.org/details/@chrisfreeland27'),
        'https://archive.org/advancedsearch.php?q=uploader%3A%40chrisfreeland27'
        '&fl%5B%5D=identifier&fl%5B%5D=title'
        '&fl%5B%5D=description&fl%5B%5D=publicdate'
        '&sort%5B%5D=addeddate+desc&rows=50&page=1&output=rss',
      );
      expect(internetArchiveFeedUrl('https://example.com/x'), isNull);
    });

    test('nativeInternetArchiveFeedUrl rewrites stored OpenRSS IA', () {
      expect(
        nativeInternetArchiveFeedUrl(
          'https://openrss.org/archive.org/details/@chrisfreeland27',
        ),
        internetArchiveFeedUrl('@chrisfreeland27'),
      );
      expect(
        nativeInternetArchiveFeedUrl('https://example.com/feed'),
        'https://example.com/feed',
      );
    });

    test('redditFeedUrl takes a name, r/name or subreddit link', () {
      expect(
        redditFeedUrl('furry'),
        'https://www.reddit.com/r/furry/new/.rss?limit=25',
      );
      expect(
        redditFeedUrl('r/Undertale'),
        'https://www.reddit.com/r/Undertale/new/.rss?limit=25',
      );
      expect(
        redditFeedUrl('https://old.reddit.com/r/furry/hot/'),
        'https://www.reddit.com/r/furry/new/.rss?limit=25',
      );
      expect(
        redditFeedUrl('https://old.reddit.com/r/furry/.rss'),
        'https://www.reddit.com/r/furry/.rss',
      );
      expect(redditFeedUrl('https://example.com/r/furry'), isNull);
      expect(redditFeedUrl(''), isNull);
    });

    test('spotifyFeedUrl takes a show URL or a bare show ID', () {
      expect(
        spotifyFeedUrl('https://open.spotify.com/show/4rOoJ6Egrf8K2IrywzwOMk'),
        'https://openrss.org/feed/open.spotify.com/show/4rOoJ6Egrf8K2IrywzwOMk',
      );
      expect(
        spotifyFeedUrl('4rOoJ6Egrf8K2IrywzwOMk'),
        'https://openrss.org/feed/open.spotify.com/show/4rOoJ6Egrf8K2IrywzwOMk',
      );
      // Only shows: an artist or album URL is not a feed.
      expect(spotifyFeedUrl('https://open.spotify.com/artist/abc'), isNull);
      expect(spotifyFeedUrl(''), isNull);
    });
    test('pinterestFeedUrl converts board/profile links to .rss (§206)', () {
      expect(
        pinterestFeedUrl('https://www.pinterest.com/okami/furry-art/'),
        'https://www.pinterest.com/okami/furry-art.rss',
      );
      expect(
        pinterestFeedUrl(
          'https://www.pinterest.com.mx/okami/furry-art/?utm_source=x#y',
        ),
        'https://www.pinterest.com/okami/furry-art.rss',
      );
      expect(
        pinterestFeedUrl('https://www.pinterest.com/okami/'),
        'https://www.pinterest.com/okami/feed.rss',
      );
      expect(
        pinterestFeedUrl('https://www.pinterest.com/okami/furry-art.rss'),
        'https://www.pinterest.com/okami/furry-art.rss',
      );
      expect(
        pinterestFeedUrl('https://www.pinterest.com/okami/feed.rss'),
        'https://www.pinterest.com/okami/feed.rss',
      );
      expect(
        pinterestFeedUrl('pinterest.com/okami/furry-art'),
        'https://www.pinterest.com/okami/furry-art.rss',
      );
      expect(
        pinterestFeedUrl('okami/furry-art'),
        'https://www.pinterest.com/okami/furry-art.rss',
      );
      expect(
        pinterestFeedUrl('@okami'),
        'https://www.pinterest.com/okami/feed.rss',
      );
      // No verified RSS: pins, search, sections, other hosts.
      expect(pinterestFeedUrl('https://www.pinterest.com/pin/123/'), isNull);
      expect(
        pinterestFeedUrl('https://www.pinterest.com/search/pins/?q=furry'),
        isNull,
      );
      expect(
        pinterestFeedUrl('https://www.pinterest.com/okami/board/section/'),
        isNull,
      );
      expect(pinterestFeedUrl('https://example.com/okami/board/'), isNull);
      expect(pinterestFeedUrl(''), isNull);
      expect(isPinterestLink('https://www.pinterest.com/pin/123/'), isTrue);
      expect(isPinterestLink('https://example.com/'), isFalse);
    });
  });
}
