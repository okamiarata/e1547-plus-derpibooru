import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// FeedClient tests: fetching through a stubbed Dio (fixtures in
/// `test/studio/data/fixtures/feeds/`) and the readable errors
/// for HTTP failures and network failures.
void main() {
  String loadXml(String name) =>
      File('test/studio/data/fixtures/feeds/$name').readAsStringSync();

  Dio stubDio({String? body, int statusCode = 200, DioException? error}) {
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (error != null) {
            handler.reject(error);
          } else {
            handler.resolve(
              Response<String>(
                requestOptions: options,
                data: body ?? '',
                statusCode: statusCode,
              ),
            );
          }
        },
      ),
    );
    return dio;
  }

  test('fetchFeed parses the fetched XML', () async {
    final FeedClient client = FeedClient(
      dio: stubDio(body: loadXml('atom-youtube.xml')),
    );
    final FeedParseResult result = await client.fetchFeed(
      'https://www.youtube.com/feeds/videos.xml?channel_id=UC_x5XG1OV2P6uZZ5FSM9Ttw',
    );
    expect(result.title, 'Google for Developers');
    expect(result.items.length, 2);
    expect(result.items.first.kind, FeedItemKind.video);
  });

  test('fetchFeed parses a JSON Feed body too', () async {
    final FeedClient client = FeedClient(
      dio: stubDio(
        body: File(
          'test/studio/data/fixtures/feeds/json-feed.json',
        ).readAsStringSync(),
      ),
    );
    final FeedParseResult result = await client.fetchFeed(
      'https://rss-bridge.org/bridge01/?action=display&bridge=YoutubeBridge&format=Json',
    );
    expect(result.title, 'Google for Developers - YouTube');
    expect(result.items.length, 3);
    expect(result.items.first.kind, FeedItemKind.video);
    expect(result.items[1].kind, FeedItemKind.audio);
  });

  test('an HTTP error becomes a readable message with the status', () async {
    final FeedClient client = FeedClient(dio: stubDio(statusCode: 404));
    await expectLater(
      client.fetchFeed('https://example.com/missing.xml'),
      throwsA(
        isA<FeedParseException>().having(
          (error) => error.message,
          'message',
          contains('HTTP 404'),
        ),
      ),
    );
  });

  test('Reddit 404 explains RSS ended, no dead subscription', () async {
    final FeedClient client = FeedClient(dio: stubDio(statusCode: 404));
    await expectLater(
      client.fetchFeed('https://www.reddit.com/r/furry/new/.rss?limit=25'),
      throwsA(
        isA<FeedParseException>().having(
          (error) => error.message,
          'message',
          allOf(contains('13 Nov 2026'), contains('No subscription')),
        ),
      ),
    );
  });

  test('an empty body becomes a readable empty-feed error', () async {
    final FeedClient client = FeedClient(dio: stubDio(body: '   '));
    await expectLater(
      client.fetchFeed('https://example.com/empty.xml'),
      throwsA(
        isA<FeedParseException>().having(
          (error) => error.message,
          'message',
          contains('empty'),
        ),
      ),
    );
  });

  test('a connection failure becomes a readable reachability error', () async {
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) => handler.reject(
          DioException(
            requestOptions: options,
            type: DioExceptionType.connectionError,
          ),
        ),
      ),
    );
    final FeedClient client = FeedClient(dio: dio);
    await expectLater(
      client.fetchFeed('https://example.com/feed.xml'),
      throwsA(
        isA<FeedParseException>().having(
          (error) => error.message,
          'message',
          contains('Could not reach'),
        ),
      ),
    );
  });

  group('youTubeFeedUrl — @handle resolution', () {
    const String channelPage =
        '<html><head><link rel="canonical" href="https://www.youtube.com/channel/UC_x5XG1OV2P6uZZ5FSM9Ttw"></head><body></body></html>';
    const String feedUrl =
        'https://www.youtube.com/feeds/videos.xml?channel_id=UC_x5XG1OV2P6uZZ5FSM9Ttw';

    test('a @handle URL resolves through the channel page', () async {
      final FeedClient client = FeedClient(dio: stubDio(body: channelPage));
      expect(
        await client.youTubeFeedUrl(
          'https://www.youtube.com/@GoogleDevelopers',
        ),
        feedUrl,
      );
    });

    test('legacy /user/ and /c/ channel pages resolve too', () async {
      final FeedClient client = FeedClient(dio: stubDio(body: channelPage));
      expect(
        await client.youTubeFeedUrl(
          'https://www.youtube.com/user/GoogleDevelopers',
        ),
        feedUrl,
      );
      expect(
        await client.youTubeFeedUrl(
          'https://www.youtube.com/c/GoogleDevelopers',
        ),
        feedUrl,
      );
    });

    test('a page with no channel ID leaves the URL alone', () async {
      final FeedClient client = FeedClient(dio: stubDio(body: '<html></html>'));
      expect(
        await client.youTubeFeedUrl('https://www.youtube.com/@Nobody'),
        isNull,
      );
    });

    test('an unreadable channel page leaves the URL alone', () async {
      final FeedClient client = FeedClient(dio: stubDio(statusCode: 404));
      expect(
        await client.youTubeFeedUrl('https://www.youtube.com/@Nobody'),
        isNull,
      );
    });

    test('shapes that need no network never fetch', () async {
      final FeedClient client = FeedClient(
        dio: stubDio(
          error: DioException(
            requestOptions: RequestOptions(path: 'https://example.com/'),
          ),
        ),
      );
      expect(
        await client.youTubeFeedUrl(
          'https://www.youtube.com/channel/UC_x5XG1OV2P6uZZ5FSM9Ttw',
        ),
        feedUrl,
      );
      expect(
        await client.youTubeFeedUrl('https://www.flayrah.com/rss.xml'),
        isNull,
      );
    });
  });

  group('youTubeChannelIdFromPage', () {
    test('prefers the feed link the page embeds', () {
      expect(
        youTubeChannelIdFromPage(
          '<link rel="alternate" type="application/rss+xml" '
          'href="https://www.youtube.com/feeds/videos.xml?channel_id=UC_x5XG1OV2P6uZZ5FSM9Ttw">',
        ),
        'UC_x5XG1OV2P6uZZ5FSM9Ttw',
      );
    });

    test('falls back to the canonical channel link', () {
      expect(
        youTubeChannelIdFromPage(
          '<link rel="canonical" href="https://www.youtube.com/channel/UC_x5XG1OV2P6uZZ5FSM9Ttw">',
        ),
        'UC_x5XG1OV2P6uZZ5FSM9Ttw',
      );
    });

    test('a bare channelId field is not trusted', () {
      // A real channel page is full of other channels; the first
      // "channelId" is usually a sidebar recommendation.
      expect(
        youTubeChannelIdFromPage('"channelId":"UC_x5XG1OV2P6uZZ5FSM9Ttw"'),
        isNull,
      );
    });

    test('a page with no channel link gives null', () {
      expect(youTubeChannelIdFromPage('<html></html>'), isNull);
    });
  });
}
