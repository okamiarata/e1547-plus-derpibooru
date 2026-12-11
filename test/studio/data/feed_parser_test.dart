import 'dart:io';

import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Feed parser tests.
///
/// Fixtures in `test/studio/data/fixtures/feeds/`:
/// - `rss-flayrah.xml`: RSS 2.0 shaped on the live Flayrah feed
///   (`https://www.flayrah.com/rss.xml`, verified 2026-12-04) —
///   CDATA HTML description, a `content:encoded` item, an
///   undated item with no description.
/// - `atom-youtube.xml`: Atom shaped on the live YouTube channel
///   feed (`feeds/videos.xml?channel_id=...`, format verified
///   against the documented structure — the crawler renders the
///   raw feed as a page, so the fixture follows the
///   `yt:videoId` / `media:group` structure instead of a live
///   capture).
/// - `rss-podcast.xml`: RSS 2.0 with audio/video enclosures and
///   a `media:content` audio item.
/// - `atom-rssbridge.xml`: Atom shaped on the live RSS-Bridge
///   YoutubeBridge output (verified live 2026-12-04 from
///   `rss-bridge.org/bridge01/` — `AtomFormat.php` shape: a
///   `rel="alternate"` link, a `rel="enclosure"` link, content
///   type html, `media:thumbnail`).
/// - `json-feed.json`: JSON Feed 1.1 shaped on RSS-Bridge's Json
///   output (same YoutubeBridge source) plus an audio
///   attachment and an item with no date.
/// - `rdf-feed.xml`: RDF (RSS 1.0) — channel + sibling items
///   with `dc:date`.
/// - `rss-empty.xml`, `not-a-feed.xml`: edge cases.
void main() {
  String loadXml(String name) =>
      File('test/studio/data/fixtures/feeds/$name').readAsStringSync();

  const String feedUrl = 'https://www.flayrah.com/rss.xml';

  group('parseFeedXml — RSS 2.0 (Flayrah)', () {
    test('parses title, items, dates and strips HTML summaries', () {
      final FeedParseResult result = parseFeedXml(
        loadXml('rss-flayrah.xml'),
        feedUrl: feedUrl,
      );
      expect(result.title, 'flayrah - furry food for thought');
      expect(result.items.length, 3);

      final FeedItem first = result.items[0];
      expect(
        first.title,
        'New Anthrodam Constructs The First Furry Convention in New York City',
      );
      expect(
        first.link,
        'https://www.flayrah.com/9672/new-anthrodam-constructs-first-furry-convention-new-york-city',
      );
      expect(first.published, DateTime.utc(2026, 12, 2, 3, 27, 49));
      expect(first.kind, FeedItemKind.article);
      expect(first.feedTitle, 'flayrah - furry food for thought');
      // CDATA HTML stripped, entities decoded, and the final
      // read-more excerpt marker removed.
      expect(first.summary, contains('One thousand furries attended'));
      expect(first.summary, contains('first furry convention'));
      expect(first.summary, isNot(contains('read more')));
      expect(first.isExcerpt, isTrue);
      expect(first.content, isNot(contains('read more')));
      expect(first.summary, isNot(contains('<')));
      expect(first.summary, isNot(contains('href')));
      expect(first.summary, contains('’'));

      final FeedItem second = result.items[1];
      expect(second.title, 'Grand Theft Fursuit Design');
      // Falls back to content:encoded when there is no description.
      expect(second.summary, contains('Grand Theft Auto game (GTA 6)'));
      expect(second.published, DateTime.utc(2026, 11, 22, 16, 41, 42));

      // The undated item sorts last, with no summary and no date.
      final FeedItem third = result.items[2];
      expect(third.title, 'Undated item without a description');
      expect(third.summary, isNull);
      expect(third.published, isNull);
    });

    test('items without title or link are skipped', () {
      const String xml = '''
        <rss version="2.0"><channel><title>T</title>
          <item><title>No link</title></item>
          <item><link>https://example.com/x</link></item>
          <item><title>Kept</title><link>https://example.com/kept</link></item>
        </channel></rss>
      ''';
      final FeedParseResult result = parseFeedXml(xml, feedUrl: feedUrl);
      expect(result.items.map((item) => item.title), ['Kept']);
    });

    test('an empty feed parses to an empty list', () {
      final FeedParseResult result = parseFeedXml(
        loadXml('rss-empty.xml'),
        feedUrl: feedUrl,
      );
      expect(result.title, 'Quiet feed');
      expect(result.items, isEmpty);
    });
  });

  group('parseFeedXml — Atom (YouTube)', () {
    test('detects videos from yt:videoId and reads media descriptions', () {
      final FeedParseResult result = parseFeedXml(
        loadXml('atom-youtube.xml'),
        feedUrl:
            'https://www.youtube.com/feeds/videos.xml?channel_id=UC_x5XG1OV2P6uZZ5FSM9Ttw',
      );
      expect(result.title, 'Google for Developers');
      expect(result.items.length, 2);

      final FeedItem first = result.items[0];
      expect(
        first.title,
        'Google Pixel 11/Pro/Fold Impressions: It Is What It Is',
      );
      expect(first.link, 'https://www.youtube.com/watch?v=o4SSoURPODY');
      expect(first.kind, FeedItemKind.video);
      expect(
        first.summary,
        'Hands on with the new Pixel phones, cameras and all.',
      );
      expect(first.published, DateTime.utc(2026, 11, 20, 18));

      final FeedItem second = result.items[1];
      expect(second.title, 'An older upload');
      expect(second.kind, FeedItemKind.video);
      expect(second.published, DateTime.utc(2026, 11, 18, 18));
    });

    test('a youtube.com link alone also marks a video', () {
      const String xml = '''
        <feed xmlns="http://www.w3.org/2005/Atom"><title>T</title>
          <entry>
            <title>Watch this</title>
            <link rel="alternate" href="https://www.youtube.com/watch?v=abc"/>
            <published>2026-12-01T00:00:00Z</published>
          </entry>
        </feed>
      ''';
      final FeedParseResult result = parseFeedXml(
        xml,
        feedUrl: 'https://example.com/feed',
      );
      expect(result.items.single.kind, FeedItemKind.video);
    });
  });

  group('parseFeedXml — multimedia kinds (podcast)', () {
    test('enclosures and media:content decide audio vs video', () {
      final FeedParseResult result = parseFeedXml(
        loadXml('rss-podcast.xml'),
        feedUrl: 'https://example.com/furryfm/rss',
      );
      expect(result.items.length, 3);
      expect(result.items[0].kind, FeedItemKind.audio);
      expect(result.items[0].title, 'Episode 42: Fursuits in summer');
      expect(result.items[1].kind, FeedItemKind.video);
      expect(result.items[1].title, 'Episode 41 (video): con vlog');
      // media:content with medium="audio" counts too.
      expect(result.items[2].kind, FeedItemKind.audio);
      expect(result.items[2].title, 'Episode 40: shownotes only');
    });
  });

  group('parseFeed — JSON Feed and RDF', () {
    test('a JSON Feed parses titles, links, summaries and kinds', () {
      final FeedParseResult result = parseFeed(
        File(
          'test/studio/data/fixtures/feeds/json-feed.json',
        ).readAsStringSync(),
        feedUrl: 'https://rss-bridge.org/bridge01/',
      );
      expect(result.title, 'Google for Developers - YouTube');
      expect(result.items.length, 3);

      final FeedItem first = result.items[0];
      expect(first.title, 'How doctors and developers are using MedGemma');
      expect(first.link, 'https://www.youtube.com/watch?v=GaPpzKrdoLk');
      expect(first.kind, FeedItemKind.video);
      expect(first.summary, contains('Healthcare workers'));
      expect(first.published, DateTime.utc(2026, 12, 3, 20, 0, 32));

      final FeedItem second = result.items[1];
      expect(second.title, 'Episode 42: Fursuits in summer');
      expect(second.kind, FeedItemKind.audio);
      expect(second.summary, 'How to stay cool in a full suit.');

      // No date → sorts last, external_url is the link.
      final FeedItem third = result.items[2];
      expect(third.title, 'Shownotes only, no date');
      expect(third.link, 'https://example.com/notes');
      expect(third.published, isNull);
    });

    test('RDF (RSS 1.0) parses channel title and dc:dates', () {
      final FeedParseResult result = parseFeed(
        loadXml('rdf-feed.xml'),
        feedUrl: 'https://example.com/old',
      );
      expect(result.title, 'Old feed');
      expect(result.items.length, 2);
      expect(result.items[0].title, 'First item');
      expect(result.items[0].published, DateTime.utc(2026, 12, 1, 10));
      expect(result.items[1].title, 'Second item');
    });

    test('the dispatcher routes JSON bodies to JSON and XML to XML', () {
      const String json =
          '{"version":"https://jsonfeed.org/version/1.1", '
          '"title":"T","items":['
          '{"id":"https://example.com/1","url":"https://example.com/1",'
          '"title":"One","date_published":"2026-12-01T00:00:00Z"}]}';
      final FeedParseResult fromJson = parseFeed(
        json,
        feedUrl: 'https://example.com/feed',
      );
      expect(fromJson.items.single.title, 'One');

      final FeedParseResult fromXml = parseFeed(
        ' <rss version="2.0"><channel><title>T</title> '
        ' <item><title>Two</title><link>https://example.com/2</link>'
        ' </item></channel></rss>',
        feedUrl: 'https://example.com/feed',
      );
      expect(fromXml.items.single.title, 'Two');
    });

    test('malformed JSON throws a readable error', () {
      expect(
        () => parseFeed('{not json', feedUrl: feedUrl),
        throwsA(isA<FeedParseException>()),
      );
    });
  });

  group('parseFeedXml — RSS-Bridge Atom', () {
    test('bridge Atom parses, including enclosure links', () {
      final FeedParseResult result = parseFeedXml(
        loadXml('atom-rssbridge.xml'),
        feedUrl: 'https://rss-bridge.org/bridge01/',
      );
      expect(result.title, 'Google for Developers - YouTube');
      expect(result.items.length, 2);

      final FeedItem first = result.items[0];
      expect(first.title, 'How doctors and developers are using MedGemma');
      expect(first.link, 'https://www.youtube.com/watch?v=GaPpzKrdoLk');
      expect(first.kind, FeedItemKind.video);
      expect(first.summary, contains('Healthcare workers'));

      // The enclosure is an Atom link, not an RSS enclosure element.
      final FeedItem second = result.items[1];
      expect(second.title, 'Podcast episode via a bridge');
      expect(second.kind, FeedItemKind.audio);
    });
  });

  group('parseFeedXml — dates', () {
    test('RFC 822 dates with numeric offsets become UTC', () {
      const String xml = '''
        <rss version="2.0"><channel><title>T</title>
          <item><title>Offset</title><link>https://example.com/a</link>
            <pubDate>Wed, 02 Dec 2026 03:27:49 +0000</pubDate></item>
          <item><title>Negative offset</title><link>https://example.com/b</link>
            <pubDate>Tue, 01 Dec 2026 22:27:49 -0500</pubDate></item>
          <item><title>GMT zone</title><link>https://example.com/c</link>
            <pubDate>Wed, 02 Dec 2026 03:27:49 GMT</pubDate></item>
          <item><title>Unreadable date</title><link>https://example.com/d</link>
            <pubDate>not a date</pubDate></item>
        </channel></rss>
      ''';
      final FeedParseResult result = parseFeedXml(xml, feedUrl: feedUrl);
      // +0000, -0500 (22:27 -0500 == 03:27 UTC next day) and GMT
      // all land on the same instant and sort before the dateless item.
      expect(result.items.length, 4);
      expect(
        result.items
            .where((item) => item.title != 'Unreadable date')
            .map((item) => item.published),
        everyElement(DateTime.utc(2026, 12, 2, 3, 27, 49)),
      );
      final FeedItem dateless = result.items.last;
      expect(dateless.title, 'Unreadable date');
      expect(dateless.published, isNull);
    });
  });

  group('parseFeedXml — errors', () {
    test('malformed XML throws a readable error', () {
      expect(
        () => parseFeedXml('<rss><channel>', feedUrl: feedUrl),
        throwsA(
          isA<FeedParseException>().having(
            (error) => error.message,
            'message',
            contains('valid feed'),
          ),
        ),
      );
    });

    test('valid XML that is not a feed throws a readable error', () {
      expect(
        () => parseFeedXml(loadXml('not-a-feed.xml'), feedUrl: feedUrl),
        throwsA(isA<FeedParseException>()),
      );
    });
  });

  group('youTubeFeedUrlFrom', () {
    test('channel page URL becomes the channel feed URL', () {
      expect(
        youTubeFeedUrlFrom(
          'https://www.youtube.com/channel/UC_x5XG1OV2P6uZZ5FSM9Ttw',
        ),
        'https://www.youtube.com/feeds/videos.xml?channel_id=UC_x5XG1OV2P6uZZ5FSM9Ttw',
      );
    });

    test('playlist URL becomes the playlist feed URL', () {
      expect(
        youTubeFeedUrlFrom(
          'https://www.youtube.com/playlist?list=PLrAXtmErZgOeiKm4sgNOknGvNjby9efdf',
        ),
        'https://www.youtube.com/feeds/videos.xml?playlist_id=PLrAXtmErZgOeiKm4sgNOknGvNjby9efdf',
      );
      expect(
        youTubeFeedUrlFrom(
          'https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=PLrAXtmErZgOeiKm4sgNOknGvNjby9efdf',
        ),
        'https://www.youtube.com/feeds/videos.xml?playlist_id=PLrAXtmErZgOeiKm4sgNOknGvNjby9efdf',
      );
    });

    test('a feed URL passes through unchanged', () {
      const String url =
          'https://www.youtube.com/feeds/videos.xml?channel_id=UC_x5XG1OV2P6uZZ5FSM9Ttw';
      expect(youTubeFeedUrlFrom(url), url);
    });

    test('a @handle URL is not converted by the sync helper', () {
      // Handles resolve through FeedClient.youTubeFeedUrl, which
      // reads the channel page (no API key) — the sync helper
      // only converts shapes that need no network.
      expect(
        youTubeFeedUrlFrom('https://www.youtube.com/@GoogleDevelopers'),
        isNull,
      );
    });

    test('non-YouTube URLs are left alone', () {
      expect(youTubeFeedUrlFrom('https://www.flayrah.com/rss.xml'), isNull);
    });
  });

  group('parseFeedXml — summaries strip style and script blocks', () {
    test('a newsletter stylesheet never reaches the summary', () {
      // Shaped on the FurryRefuge news feed Okami screenshotted
      // (2026-12-04): a MailPoet <style> block inside the CDATA
      // description leaked its whole CSS into the item subtitle.
      const String xml = '''
        <rss version="2.0"><channel><title>FurryRefuge News</title>
          <item><title>Yesterday in the Furry Fandom</title>
            <link>https://news.furryrefuge.com/yesterday</link>
            <description><![CDATA[<style type="text/css">@media screen and (max-width: 480px) { .mailpoet_button {width:100% !important;} } @media screen and (max-width: 480px) { .mailpoet_text {width:100% !important;} }</style><p>Yesterday in the Furry Fandom</p><p>The news of the day.</p>]]></description>
            <pubDate>Mon, 30 Nov 2026 12:00:00 +0000</pubDate>
          </item>
        </channel></rss>
      ''';
      final FeedParseResult result = parseFeedXml(
        xml,
        feedUrl: 'https://news.furryrefuge.com/',
      );
      final FeedItem item = result.items.single;
      expect(item.summary, contains('The news of the day.'));
      expect(item.summary, isNot(contains('mailpoet')));
      expect(item.summary, isNot(contains('@media')));
      expect(item.summary, isNot(contains('480px')));
      expect(item.summary, isNot(contains('!important')));
    });

    test('script blocks are stripped the same way', () {
      const String xml = '''
        <rss version="2.0"><channel><title>T</title>
          <item><title>Scripted</title><link>https://example.com/a</link>
            <description><![CDATA[<script>track('x');</script><p>Real text.</p>]]></description>
          </item>
        </channel></rss>
      ''';
      final FeedItem item = parseFeedXml(
        xml,
        feedUrl: 'https://example.com/feed',
      ).items.single;
      expect(item.summary, 'Real text.');
      expect(item.summary, isNot(contains('track')));
    });
  });

  group('parseFeedXml — content, media and images', () {
    test('RSS keeps the enclosure media URL and wraps plain bodies', () {
      final FeedParseResult result = parseFeedXml(
        loadXml('rss-podcast.xml'),
        feedUrl: 'https://example.com/furryfm/rss',
      );
      expect(result.items[0].mediaUrl, 'https://example.com/furryfm/ep42.mp3');
      expect(result.items[1].mediaUrl, 'https://example.com/furryfm/ep41.mp4');
      expect(result.items[2].mediaUrl, 'https://example.com/furryfm/ep40.mp3');
      // A plain-text description becomes a paragraph body.
      expect(
        result.items[0].content,
        '<p>How to stay cool in a full suit.</p>',
      );
    });

    test('RSS content:encoded is the body, description the fallback', () {
      final FeedParseResult result = parseFeedXml(
        loadXml('rss-flayrah.xml'),
        feedUrl: feedUrl,
      );
      expect(
        result.items[0].content,
        contains('One thousand furries attended'),
      );
      expect(
        result.items[1].content,
        contains('Grand Theft Auto game (GTA 6)'),
      );
    });

    test('short WordPress subtitle body is an excerpt candidate', () {
      expect(
        feedContentIsExcerpt(
          '<p>拉丁美洲兽迷在新影片中讲述在地成本</p>',
          'https://example.com/article',
        ),
        isTrue,
      );
      expect(
        feedContentIsExcerpt(
          '<p>${'Full article body text. ' * 20}</p>',
          'https://example.com/article',
        ),
        isFalse,
      );
    });

    test('pixivision View more body is an excerpt candidate', () {
      const String link = 'https://www.pixivision.net/en/a/12310';
      final String html =
          '<p>${'Intro paragraph. ' * 20}</p>'
          '<p><a href="$link">View more</a></p>';
      expect(feedContentIsExcerpt(html, link), isTrue);
      expect(stripFeedExcerptMarker(html, link), isNot(contains('View more')));
      const String jaLink = 'https://www.pixivision.net/ja/a/12310';
      expect(
        feedContentIsExcerpt(
          '<p>${'紹介文です。' * 40}</p><p><a href="$jaLink">もっと見る</a></p>',
          jaLink,
        ),
        isTrue,
      );
    });

    test('Atom keeps the thumbnail as the image and no flash media URL', () {
      final FeedParseResult result = parseFeedXml(
        loadXml('atom-youtube.xml'),
        feedUrl:
            'https://www.youtube.com/feeds/videos.xml?channel_id=UC_x5XG1OV2P6uZZ5FSM9Ttw',
      );
      expect(
        result.items[0].imageUrl,
        'https://i4.ytimg.com/vi/o4SSoURPODY/hqdefault.jpg',
      );
      // The YouTube media:content is a Flash player URL, not the
      // video — the reader embeds from the watch link instead.
      expect(result.items[0].mediaUrl, isNull);
      expect(result.items[1].imageUrl, isNull);
    });

    test('RSS-Bridge Atom keeps thumbnails and enclosure links', () {
      final FeedParseResult result = parseFeedXml(
        loadXml('atom-rssbridge.xml'),
        feedUrl: 'https://rss-bridge.org/bridge01/',
      );
      expect(
        result.items[0].imageUrl,
        'https://img.youtube.com/vi/GaPpzKrdoLk/0.jpg',
      );
      expect(result.items[1].mediaUrl, 'https://example.com/ep42.mp3');
    });

    test('the first image in the body becomes the image', () {
      const String xml = '''
        <rss version="2.0"><channel><title>T</title>
          <item><title>Pic</title><link>https://example.com/pic</link>
            <description><![CDATA[<p>Look at this</p><img src="https://example.com/pic.jpg" alt="pic">]]></description>
          </item>
        </channel></rss>
      ''';
      final FeedItem item = parseFeedXml(
        xml,
        feedUrl: 'https://example.com/feed',
      ).items.single;
      expect(item.imageUrl, 'https://example.com/pic.jpg');
      expect(item.content, contains('<img src="https://example.com/pic.jpg"'));
    });
  });

  group('parseFeed — JSON Feed content and media', () {
    test('content_html, attachments and plain-text wrapping', () {
      final FeedParseResult result = parseFeed(
        File(
          'test/studio/data/fixtures/feeds/json-feed.json',
        ).readAsStringSync(),
        feedUrl: 'https://rss-bridge.org/bridge01/',
      );
      expect(result.items[0].mediaUrl, 'https://example.com/medgemma.mp4');
      expect(
        result.items[0].content,
        '<p>Healthcare workers in hospitals face high patient volumes.</p>',
      );
      expect(result.items[1].mediaUrl, 'https://example.com/ep42.mp3');
      expect(
        result.items[1].content,
        '<p>How to stay cool in a full suit. Shownotes inside.</p>',
      );
      expect(result.items[2].content, '<p>Plain text shownotes.</p>');
      expect(result.items[2].mediaUrl, isNull);
      expect(result.items[2].imageUrl, isNull);
    });
  });

  group('FeedCategory / FeedItemKind', () {
    test('unknown names fall back to the defaults', () {
      expect(FeedCategory.fromName('mystery'), FeedCategory.general);
      expect(FeedCategory.fromName(null), FeedCategory.general);
      expect(FeedItemKind.fromName('mystery'), FeedItemKind.article);
    });

    test('all seven feed categories exist with labels', () {
      expect(FeedCategory.values.map((category) => category.name), [
        'news',
        'music',
        'videos',
        'projects',
        'games',
        'community',
        'general',
      ]);
      expect(FeedCategory.values.map((category) => category.label), [
        'News',
        'Music',
        'Videos',
        'Projects',
        'Games',
        'Community',
        'General',
      ]);
    });
  });

  group('FeedItem tags (round 25)', () {
    test('RSS <category> elements are captured, trimmed, de-duplicated', () {
      const String xml =
          ' <?xml version="1.0"?><rss version="2.0"><channel>'
          ' <title>News</title>'
          ' <item><title>Tagged</title><link>https://example.com/a</link>'
          ' <category> furry </category><category>news</category>'
          ' <category>furry</category></item>'
          ' <item><title>Untagged</title><link>https://example.com/b</link>'
          ' </item>'
          ' </channel></rss>';
      final FeedParseResult result = parseFeedXml(xml, feedUrl: feedUrl);
      expect(result.items.length, 2);
      expect(result.items[0].tags, ['furry', 'news']);
      expect(result.items[1].tags, isEmpty);
    });

    test('Atom <category term> wins, element text is the fallback', () {
      const String xml =
          ' <?xml version="1.0"?><feed xmlns="http://www.w3.org/2005/Atom">'
          ' <title>Videos</title>'
          ' <entry><title>Termed</title>'
          ' <link rel="alternate" href="https://example.com/a"/>'
          ' <category term="animation"/><category>music video</category>'
          ' </entry></feed>';
      final FeedParseResult result = parseFeedXml(xml, feedUrl: feedUrl);
      expect(result.items.length, 1);
      expect(result.items[0].tags, ['animation', 'music video']);
    });

    test('JSON Feed tags: strings and label objects', () {
      final FeedParseResult result = parseFeedJson({
        'title': 'Feed',
        'items': [
          {
            'title': 'Tagged',
            'url': 'https://example.com/a',
            'tags': [
              'art',
              {'label': 'tutorial'},
              {'term': 'process'},
              'art',
            ],
          },
          {'title': 'Untagged', 'url': 'https://example.com/b'},
        ],
      }, feedUrl: feedUrl);
      expect(result.items.length, 2);
      expect(result.items[0].tags, ['art', 'tutorial', 'process']);
      expect(result.items[1].tags, isEmpty);
    });
  });
}
