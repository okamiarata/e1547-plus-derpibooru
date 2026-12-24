import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/shared/data/website_document.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

StreamingSource _src(StreamingSourceKind kind, String name) => StreamingSource(
  name: name,
  kind: kind,
  baseUrl: 'https://www.tiktok.com',
  secret: 'sessionid=abc',
);

class _Fake implements HttpClientAdapter {
  _Fake(this.handler);
  final ResponseBody Function(RequestOptions options) handler;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async => handler(options);
  @override
  void close({bool force = false}) {}
}

Dio _dio(Object data) => Dio()
  ..httpClientAdapter = _Fake(
    (_) => ResponseBody.fromString(
      jsonEncode(data),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    ),
  );

void main() {
  tearDown(() {
    websiteJsonFetcher = null;
    websiteJsonPoster = null;
  });

  test('§973 TikTok Live empty hidden leg falls to Dio rows', () async {
    websiteJsonFetcher = ({required pageUrl, required url, headers = const {}}) async =>
        jsonEncode({'data': [], 'status_code': 0});
    final entries = await browseTikTokLiveSection(
      _src(StreamingSourceKind.tiktok, 'TikTok Live'),
      StreamingBrowseMode.newStreams,
      dio: _dio({
        'data': [
          {
            'data': {
              'data': {
                'id': 1,
                'title': 'Live art',
                'user_count': 12,
                'cover_url': 'https://example.com/c.jpg',
                'owner': {'unique_id': 'artist', 'nickname': 'Artist'},
              },
            },
          },
        ],
      }),
    );
    // dio injected skips hidden in tiktokApiGet; rows
    // still parse nested data.data with cover_url.
    expect(entries, hasLength(1));
    expect(entries.single.thumbnailUrl, 'https://example.com/c.jpg');
    expect(tiktokPayloadHasRows({'data': []}), isFalse);
    expect(
      tiktokPayloadHasRows({
        'data': [1],
      }),
      isTrue,
    );
  });

  test('§973 AnimeOnsen hidden XHR first, preset sign-in only', () async {
    var hiddenCalls = 0;
    websiteJsonFetcher = ({required pageUrl, required url, headers = const {}}) async {
      hiddenCalls++;
      return jsonEncode({
        'content': [
          {
            'content_id': 'abc',
            'content_title_en': 'Show',
            'total_episodes': 3,
          },
        ],
      });
    };
    final entries = await fetchAnimeOnsenHome(
      _src(StreamingSourceKind.animeonsen, 'AnimeOnsen'),
      dio: _dio({'content': []}),
    );
    expect(hiddenCalls, greaterThan(0));
    expect(entries.first.title, 'Show');
    expect(entries.first.thumbnailUrl, contains('/v4/image/'));
    final presets = streamingPresets.where(
      (p) => p.kind == StreamingSourceKind.animeonsen,
    );
    expect(presets, isNotEmpty);
    for (final p in presets) {
      expect(p.authOptions, ['web']);
    }
  });
}
