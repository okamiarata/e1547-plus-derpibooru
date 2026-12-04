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
}
