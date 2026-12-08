import 'package:dio/dio.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Telegram guest channels in Feeds: channel-name normalization,
/// the t.me/s preview parser (text/media, no placeholder), the
/// exact no-preview/rate-limit errors, and human-paced
/// sequential fetching. Fixture HTML follows the preview shape
/// verified in the source evaluation (tgme_widget_message_*).
void main() {
  const String preview = '''
<html><head><meta property="og:title" content="Furry Art Daily"></head>
<body>
<div class="tgme_channel_info">
  <div class="tgme_channel_info_header_title"><span>Furry Art Daily</span></div>
</div>
<div class="tgme_widget_message_wrap">
  <div class="tgme_widget_message" data-post="furryartdaily/10">
    <div class="tgme_widget_message_text">Morning sketch #furry #art</div>
    <div class="tgme_widget_message_info">
      <span class="tgme_widget_message_views">1.2K</span>
      <a class="tgme_widget_message_date">
        <time datetime="2026-12-07T10:00:00+00:00">10:00</time>
      </a>
    </div>
  </div>
</div>
<div class="tgme_widget_message_wrap">
  <div class="tgme_widget_message" data-post="furryartdaily/11">
    <a class="tgme_widget_message_photo_wrap"
       style="background-image:url('https://cdn1.telesco.pe/file/photo1')"></a>
    <a class="tgme_widget_message_photo_wrap"
       style="background-image:url('https://cdn1.telesco.pe/file/photo2')"></a>
    <div class="tgme_widget_message_text">Two new pieces</div>
    <time datetime="2026-12-07T11:00:00+00:00">11:00</time>
  </div>
</div>
<div class="tgme_widget_message_wrap">
  <div class="tgme_widget_message" data-post="furryartdaily/12">
    <video src="https://cdn1.telesco.pe/file/clip.mp4?token=abc"
           poster="https://cdn1.telesco.pe/file/poster"></video>
    <time datetime="2026-12-07T12:00:00+00:00">12:00</time>
  </div>
</div>
</body></html>
''';

  Dio stubDio({
    String body = preview,
    int statusCode = 200,
    void Function(RequestOptions options)? onRequest,
  }) {
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          onRequest?.call(options);
          handler.resolve(
            Response<String>(
              requestOptions: options,
              data: body,
              statusCode: statusCode,
            ),
          );
        },
      ),
    );
    return dio;
  }

  group('normalizeTelegramChannel', () {
    test('accepts names, @names and t.me links', () {
      expect(normalizeTelegramChannel('@furryartdaily'), 'furryartdaily');
      expect(normalizeTelegramChannel('furryartdaily'), 'furryartdaily');
      expect(
        normalizeTelegramChannel('https://t.me/furryartdaily'),
        'furryartdaily',
      );
      expect(
        normalizeTelegramChannel('https://t.me/s/furryartdaily'),
        'furryartdaily',
      );
      expect(
        telegramFeedUrlFrom('@furryartdaily'),
        'https://t.me/s/furryartdaily',
      );
      expect(
        telegramChannelFromFeedUrl('https://t.me/s/furryartdaily'),
        'furryartdaily',
      );
    });

    test('rejects unusable names and other hosts', () {
      expect(normalizeTelegramChannel(''), isNull);
      expect(normalizeTelegramChannel('@ab'), isNull);
      expect(normalizeTelegramChannel('1channel'), isNull);
      expect(normalizeTelegramChannel('has space'), isNull);
      expect(normalizeTelegramChannel('https://example.com/channel'), isNull);
      expect(telegramChannelFromFeedUrl('https://t.me/furryartdaily'), isNull);
      expect(isTelegramFeedUrl('https://example.com/feed.xml'), isFalse);
    });
  });

  group('parseTelegramPreview', () {
    test('text, photo and video posts, newest first', () {
      final FeedParseResult result = parseTelegramPreview(
        preview,
        channel: 'furryartdaily',
        feedUrl: 'https://t.me/s/furryartdaily',
        nsfw: true,
      );
      expect(result.title, 'Furry Art Daily');
      expect(result.items, hasLength(3));

      final FeedItem video = result.items[0];
      expect(video.link, 'https://t.me/furryartdaily/12');
      expect(video.kind, FeedItemKind.video);
      expect(video.mediaUrl, contains('clip.mp4'));
      expect(video.imageUrl, 'https://cdn1.telesco.pe/file/poster');
      expect(video.content, contains('<video'));
      expect(video.nsfw, isTrue);

      final FeedItem photos = result.items[1];
      expect(photos.title, 'Two new pieces');
      expect(photos.imageUrl, 'https://cdn1.telesco.pe/file/photo1');
      expect(photos.content, contains('photo1'));
      expect(photos.content, contains('photo2'));

      final FeedItem text = result.items[2];
      expect(text.title, 'Morning sketch #furry #art');
      expect(text.summary, contains('Morning sketch'));
      // Text-only: no image at all, never a placeholder.
      expect(text.imageUrl, isNull);
      expect(text.mediaUrl, isNull);
      expect(text.kind, FeedItemKind.article);
      expect(text.tags, ['furry', 'art']);
      expect(text.published, DateTime.utc(2026, 12, 7, 10));
    });

    test('a page that is not a preview is an exact error', () {
      expect(
        () => parseTelegramPreview(
          '<html><body>landing</body></html>',
          channel: 'nopechannel',
          feedUrl: 'https://t.me/s/nopechannel',
        ),
        throwsA(
          isA<FeedParseException>().having(
            (error) => error.message,
            'message',
            contains('has no public preview'),
          ),
        ),
      );
    });
  });

  group('FeedClient telegram fetch', () {
    test('fetches the preview without following redirects', () async {
      bool? followRedirects;
      final FeedClient client = FeedClient(
        dio: stubDio(
          onRequest: (options) => followRedirects = options.followRedirects,
        ),
        telegramDelay: (_) async {},
      );
      final FeedParseResult result = await client.fetchFeed(
        'https://t.me/s/furryartdaily',
      );
      expect(result.items, hasLength(3));
      expect(followRedirects, isFalse);
    });

    test('a redirect away from /s/ is the no-preview error', () async {
      final FeedClient client = FeedClient(
        dio: stubDio(body: '', statusCode: 302),
        telegramDelay: (_) async {},
      );
      await expectLater(
        client.fetchFeed('https://t.me/s/privatechannel'),
        throwsA(
          isA<FeedParseException>().having(
            (error) => error.message,
            'message',
            contains('@privatechannel has no public preview'),
          ),
        ),
      );
    });

    test('HTTP 429 is the exact rate-limit error', () async {
      final FeedClient client = FeedClient(
        dio: stubDio(body: '', statusCode: 429),
        telegramDelay: (_) async {},
      );
      await expectLater(
        client.fetchFeed('https://t.me/s/furryartdaily'),
        throwsA(
          isA<FeedParseException>().having(
            (error) => error.message,
            'message',
            contains('rate-limited'),
          ),
        ),
      );
    });

    test('multiple channels fetch sequentially, paced', () async {
      int inFlight = 0;
      int maxInFlight = 0;
      final List<Duration> waits = [];
      final Dio dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) async {
            inFlight++;
            maxInFlight = maxInFlight < inFlight ? inFlight : maxInFlight;
            await Future<void>.delayed(const Duration(milliseconds: 20));
            inFlight--;
            handler.resolve(
              Response<String>(
                requestOptions: options,
                data: preview,
                statusCode: 200,
              ),
            );
          },
        ),
      );
      final FeedClient client = FeedClient(
        dio: dio,
        telegramDelay: (duration) async => waits.add(duration),
      );
      await Future.wait([
        client.fetchFeed('https://t.me/s/furryartdaily'),
        client.fetchFeed('https://t.me/s/otherchannel'),
        client.fetchFeed('https://t.me/s/thirdchannel'),
      ]);
      expect(maxInFlight, 1);
      // Starts are paced at least a second apart: the second
      // and third fetches each waited (the injected delay
      // records instead of really waiting).
      expect(waits, hasLength(2));
      expect(waits.every((wait) => wait > Duration.zero), isTrue);
    });
  });
}
