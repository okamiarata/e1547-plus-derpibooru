import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

class _Fake implements HttpClientAdapter {
  _Fake(this.handler);
  final ResponseBody Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object? body) => ResponseBody.fromString(
  jsonEncode(body),
  200,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

ResponseBody _html(String body) => ResponseBody.fromString(
  body,
  200,
  headers: {
    Headers.contentTypeHeader: ['text/html'],
  },
);

void main() {
  test('§883 TikTok Home empty shell falls through to API', () async {
    final fake = _Fake((options) {
      if (options.uri.path.contains('/api/recommend/item_list')) {
        return _json({
          'statusCode': 0,
          'itemList': [
            {
              'id': '7703310543288847617',
              'desc': 'Video lobo',
              'author': {'uniqueId': 'creadora', 'nickname': 'Creadora'},
              'video': {'cover': 'https://p16-sign.tiktokcdn.com/c.jpg'},
            },
          ],
        });
      }
      return _html('<html><body>shell</body></html>');
    });
    final dio = Dio()..httpClientAdapter = fake;
    const source = StreamingSource(
      name: 'TikTok Video',
      kind: StreamingSourceKind.tiktok,
      baseUrl: 'https://www.tiktok.com/foryou',
      secret: 'sessionid=abc',
    );
    final entries = await browseTikTokSection(
      source,
      StreamingBrowseMode.newStreams,
      dio: dio,
    );
    expect(entries.single.title, 'Video lobo');
    expect(
      fake.requests.any((r) => r.uri.path.contains('/api/recommend/item_list')),
      isTrue,
    );
  });

  test('§884 YouTube Home empty shell falls to FEwhat_to_watch', () async {
    final fake = _Fake((options) {
      if (options.uri.path.contains('/youtubei/v1/browse')) {
        return _json({
          'contents': [
            {
              'lockupViewModel': {
                'contentId': 'abcdefghijk',
                'contentType': 'LOCKUP_CONTENT_TYPE_VIDEO',
                'metadata': {
                  'lockupMetadataViewModel': {
                    'title': {'content': 'Video lobo'},
                  },
                },
              },
            },
          ],
        });
      }
      return _html('<html><body>shell</body></html>');
    });
    final dio = Dio()..httpClientAdapter = fake;
    const source = StreamingSource(
      name: 'YouTube',
      kind: StreamingSourceKind.youtube,
      baseUrl: 'https://www.youtube.com',
      secret: 'SAPISID=abc',
    );
    final entries = await browseYouTubeSection(
      source,
      StreamingBrowseMode.newStreams,
      dio: dio,
    );
    expect(entries.single.title, 'Video lobo');
    expect(
      fake.requests.any((r) => r.uri.path.contains('/youtubei/v1/browse')),
      isTrue,
    );
  });
}
