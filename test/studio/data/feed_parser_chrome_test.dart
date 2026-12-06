import 'dart:io';

import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Feed parser chrome-blacklist tests (Part A).
///
/// The cover is the first CONTENT image, never site chrome:
/// a Blogger author avatar as `media:thumbnail`, MailPoet
/// social icons, store badges, the site logo, a repeated
/// banner, or an `.svg` placeholder. A real video thumbnail
/// (YouTube 480x360) still becomes the cover. Fixtures live in
/// `test/studio/data/fixtures/feeds/`; the small cases are
/// inline XML shaped on the feeds checked 2026-12-05 (see
/// `hidden_files/feed-recommendations-blacklist.md`).
void main() {
  String loadXml(String name) =>
      File('test/studio/data/fixtures/feeds/$name').readAsStringSync();

  const String feedUrl = 'https://example.com/feed';

  group('media:thumbnail is never an avatar cover', () {
    test('a Blogger author avatar thumbnail is skipped', () {
      // Shaped on Equestria Daily (Blogger Atom): the
      // media:thumbnail is the author's avatar
      // (blogger.googleusercontent.com .../s220/..., 32x31)
      // and the real post image lives in <content>.
      const String xml = '''
        <feed xmlns="http://www.w3.org/2005/Atom"
            xmlns:media="http://search.yahoo.com/mrss/">
          <title>Equestria Daily</title>
          <entry>
            <title>Comic Con news</title>
            <link rel="alternate" href="https://www.equestriadaily.com/2026/12/comic-con-news.html"/>
            <published>2026-12-05T00:00:00Z</published>
            <media:thumbnail url="https://blogger.googleusercontent.com/img/b/R29vZ2xl/AVvXsEj/s220/1.JPG" width="32" height="31"/>
            <content type="html">&lt;img src="https://blogger.googleusercontent.com/img/b/R29vZ2xl/AVvXsEj/s600/post-image.png"&gt;</content>
          </entry>
        </feed>
      ''';
      final FeedItem item = parseFeedXml(xml, feedUrl: feedUrl).items.single;
      expect(
        item.imageUrl,
        'https://blogger.googleusercontent.com/img/b/R29vZ2xl/AVvXsEj/s600/post-image.png',
      );
    });

    test('a tiny thumbnail is skipped even without the avatar host', () {
      const String xml = '''
        <rss version="2.0" xmlns:media="http://search.yahoo.com/mrss/">
          <channel><title>T</title>
            <item><title>Pic</title><link>https://example.com/pic</link>
              <media:thumbnail url="https://example.com/avatar.png" width="48" height="48"/>
              <description><![CDATA[<img src="https://example.com/real.jpg">]]></description>
            </item>
          </channel>
        </rss>
      ''';
      final FeedItem item = parseFeedXml(xml, feedUrl: feedUrl).items.single;
      expect(item.imageUrl, 'https://example.com/real.jpg');
    });

    test('a thumbnail with no size attributes still becomes the cover', () {
      const String xml = '''
        <rss version="2.0" xmlns:media="http://search.yahoo.com/mrss/">
          <channel><title>T</title>
            <item><title>Pic</title><link>https://example.com/pic</link>
              <media:thumbnail url="https://example.com/thumb.jpg"/>
            </item>
          </channel>
        </rss>
      ''';
      final FeedItem item = parseFeedXml(xml, feedUrl: feedUrl).items.single;
      expect(item.imageUrl, 'https://example.com/thumb.jpg');
    });
  });

  group('YouTube thumbnails still work', () {
    test('the 480x360 media:thumbnail stays the video cover', () {
      final FeedParseResult result = parseFeedXml(
        loadXml('atom-youtube.xml'),
        feedUrl:
            'https://www.youtube.com/feeds/videos.xml?channel_id=UC_x5XG1OV2P6uZZ5FSM9Ttw',
      );
      expect(
        result.items[0].imageUrl,
        'https://i4.ytimg.com/vi/o4SSoURPODY/hqdefault.jpg',
      );
    });

    test('an RSS-Bridge thumbnail stays the cover', () {
      final FeedParseResult result = parseFeedXml(
        loadXml('atom-rssbridge.xml'),
        feedUrl: 'https://rss-bridge.org/bridge01/',
      );
      expect(
        result.items[0].imageUrl,
        'https://img.youtube.com/vi/GaPpzKrdoLk/0.jpg',
      );
    });
  });

  group('chrome URLs are never covers', () {
    test('social-icons, badges and the known logo URLs are skipped', () {
      // Shaped on the Furry Refuge newsletter HTML: the logo,
      // MailPoet social icons, the Google Play badge, the
      // Telegram and Discord icons all come before the real
      // content image.
      const String xml = '''
        <rss version="2.0"><channel><title>FurryRefuge News</title>
          <item><title>Yesterday in the Furry Fandom</title>
            <link>https://news.furryrefuge.com/yesterday</link>
            <description><![CDATA[
              <img src="https://news.furryrefuge.com/wp-content/uploads/2023/05/FURRY_REFUGE-01_2048x2048.png" alt="Furry Refuge Furry Hangout">
              <img src="https://news.furryrefuge.com/wp-content/plugins/mailpoet/assets/img/newsletter_editor/social-icons/06-full-symbol-color/Facebook.png" width="32" height="32">
              <img src="https://upload.wikimedia.org/wikipedia/commons/thumb/7/78/Google_Play_Store_badge_EN.svg/250px-Google_Play_Store_badge_EN.svg.png">
              <img src="https://pngimg.com/uploads/telegram/telegram_PNG36.png">
              <img src="https://logos-world.net/wp-content/uploads/2020/12/Discord-Emblem.png">
              <img src="https://news.furryrefuge.com/wp-content/uploads/2026/11/real-story.jpg">
            ]]></description>
          </item>
        </channel></rss>
      ''';
      final FeedItem item = parseFeedXml(xml, feedUrl: feedUrl).items.single;
      expect(
        item.imageUrl,
        'https://news.furryrefuge.com/wp-content/uploads/2026/11/real-story.jpg',
      );
    });

    test('an App Store badge is skipped the same way', () {
      const String xml = '''
        <rss version="2.0"><channel><title>T</title>
          <item><title>Pic</title><link>https://example.com/pic</link>
            <description><![CDATA[
              <img src="https://example.com/badges/Download_on_the_App_Store_badge.png">
              <img src="https://example.com/real.jpg">
            ]]></description>
          </item>
        </channel></rss>
      ''';
      final FeedItem item = parseFeedXml(xml, feedUrl: feedUrl).items.single;
      expect(item.imageUrl, 'https://example.com/real.jpg');
    });

    test('an .svg placeholder / logo image is skipped', () {
      // Shaped on furryfurry.cn's placeholder thumbnail.
      const String xml = '''
        <rss version="2.0"><channel><title>T</title>
          <item><title>Pic</title><link>https://example.com/pic</link>
            <description><![CDATA[
              <img src="https://furryfurry.cn/placeholders/thumbnail-lg.svg">
              <img src="https://example.com/real.jpg">
            ]]></description>
          </item>
        </channel></rss>
      ''';
      final FeedItem item = parseFeedXml(xml, feedUrl: feedUrl).items.single;
      expect(item.imageUrl, 'https://example.com/real.jpg');
    });

    test('a plain .svg that is not a placeholder or logo still counts', () {
      const String xml = '''
        <rss version="2.0"><channel><title>T</title>
          <item><title>Pic</title><link>https://example.com/pic</link>
            <description><![CDATA[<img src="https://example.com/diagram.svg">]]></description>
          </item>
        </channel></rss>
      ''';
      final FeedItem item = parseFeedXml(xml, feedUrl: feedUrl).items.single;
      expect(item.imageUrl, 'https://example.com/diagram.svg');
    });

    test('an item with only chrome images has no cover', () {
      const String xml = '''
        <rss version="2.0"><channel><title>T</title>
          <item><title>Pic</title><link>https://example.com/pic</link>
            <description><![CDATA[
              <img src="https://news.furryrefuge.com/wp-content/uploads/2023/05/FURRY_REFUGE-01_2048x2048.png">
            ]]></description>
          </item>
        </channel></rss>
      ''';
      final FeedItem item = parseFeedXml(xml, feedUrl: feedUrl).items.single;
      expect(item.imageUrl, isNull);
    });
  });

  group('a repeated image is chrome, not a cover', () {
    String feedWithLogo({required int items, required int withLogo}) {
      final StringBuffer buffer = StringBuffer(
        '<rss version="2.0"><channel><title>T</title>',
      );
      for (int i = 0; i < items; i++) {
        final bool hasLogo = i < withLogo;
        buffer.write(
          '<item><title>Item $i</title><link>https://example.com/$i</link> '
          '<pubDate>Mon, 0${i + 1} Nov 2026 12:00:00 +0000</pubDate> '
          '<description><![CDATA['
          '${hasLogo ? '<img src="https://example.com/logo.png">' : ''}'
          '<img src="https://example.com/real-$i.jpg"> '
          ']]></description></item>',
        );
      }
      buffer.write('</channel></rss>');
      return buffer.toString();
    }

    test('a logo in every item falls back to the next image', () {
      final FeedParseResult result = parseFeedXml(
        feedWithLogo(items: 4, withLogo: 4),
        feedUrl: feedUrl,
      );
      expect(result.items.length, 4);
      for (int i = 0; i < 4; i++) {
        expect(result.items[i].imageUrl, contains('real-'));
        expect(result.items[i].imageUrl, isNot(contains('logo.png')));
      }
    });

    test('a banner in 3 of 5 items is dropped too', () {
      final FeedParseResult result = parseFeedXml(
        feedWithLogo(items: 5, withLogo: 3),
        feedUrl: feedUrl,
      );
      expect(result.items.length, 5);
      for (final FeedItem item in result.items) {
        expect(item.imageUrl, isNot(contains('logo.png')));
      }
    });

    test('an image in only 2 of 4 items is not chrome', () {
      // 2 < 3, and 2 is not more than half of 4 — the repeat
      // rule does not fire, so the shared image stays a cover
      // where it is first.
      final FeedParseResult result = parseFeedXml(
        feedWithLogo(items: 4, withLogo: 2),
        feedUrl: feedUrl,
      );
      expect(result.items.length, 4);
      expect(
        result.items.where(
          (item) => item.imageUrl == 'https://example.com/logo.png',
        ),
        hasLength(2),
      );
    });

    test('a repeated image with no fallback leaves no cover', () {
      const String xml = '''
        <rss version="2.0"><channel><title>T</title>
          <item><title>A</title><link>https://example.com/a</link>
            <description><![CDATA[<img src="https://example.com/logo.png">]]></description></item>
          <item><title>B</title><link>https://example.com/b</link>
            <description><![CDATA[<img src="https://example.com/logo.png">]]></description></item>
          <item><title>C</title><link>https://example.com/c</link>
            <description><![CDATA[<img src="https://example.com/logo.png">]]></description></item>
        </channel></rss>
      ''';
      final FeedParseResult result = parseFeedXml(xml, feedUrl: feedUrl);
      expect(result.items.map((item) => item.imageUrl), [
        isNull,
        isNull,
        isNull,
      ]);
    });
  });

  group('SoundCloud enclosures', () {
    test('a SoundCloud mp3 enclosure is audio with an mp3 media URL', () {
      final FeedParseResult result = parseFeedXml(
        loadXml('rss-soundcloud.xml'),
        feedUrl:
            'https://feeds.soundcloud.com/users/soundcloud:users:1525250/sounds.rss',
      );
      expect(result.title, 'DAYS like NIGHTS Radio');
      expect(result.items.length, 2);

      final FeedItem first = result.items[0];
      expect(first.title, 'DAYS like NIGHTS 472 - Guestmix by Rem Siman');
      expect(first.kind, FeedItemKind.audio);
      expect(
        first.mediaUrl,
        'https://feeds.soundcloud.com/stream/1234567890-1525250-days-like-nights-472.mp3',
      );
      expect(first.published, DateTime.utc(2026, 11, 30, 12));

      final FeedItem second = result.items[1];
      expect(second.kind, FeedItemKind.audio);
      expect(
        second.mediaUrl,
        'https://feeds.soundcloud.com/stream/1234567889-1525250-days-like-nights-471.mp3',
      );
    });
  });
}
