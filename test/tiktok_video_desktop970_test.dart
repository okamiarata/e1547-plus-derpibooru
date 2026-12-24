import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§970 TikTok Video preset removed on desktop only', () {
    final video = streamingPresets.where((p) => p.name == 'TikTok Video');
    expect(video.length, 2);
    for (final preset in video) {
      expect(tiktokVideoPresetRemoved(preset, desktop: true), isTrue);
      expect(tiktokVideoPresetRemoved(preset, desktop: false), isFalse);
    }
    final live = streamingPresets.singleWhere((p) => p.name == 'TikTok Live');
    expect(tiktokVideoPresetRemoved(live, desktop: true), isFalse);
  });

  test('§970 saved TikTok Video hidden on desktop, Live stays', () {
    final video = StreamingSource(
      name: 'TikTok Video',
      kind: StreamingSourceKind.tiktok,
      baseUrl: 'https://www.tiktok.com/foryou',
    );
    final live = StreamingSource(
      name: 'TikTok Live',
      kind: StreamingSourceKind.tiktok,
      baseUrl: 'https://www.tiktok.com/live',
    );
    expect(tiktokVideoSourceRemoved(video, desktop: true), isTrue);
    expect(tiktokVideoSourceRemoved(video, desktop: false), isFalse);
    expect(tiktokVideoSourceRemoved(live, desktop: true), isFalse);
  });

  test('§970 Live Home second channel leg loads cards', () async {
    final List<String> channels = [];
    final dio = Dio()
      ..httpClientAdapter = _Fake((options) {
        final String channel = options.uri.queryParameters['channel_id'] ?? '';
        channels.add(channel);
        return _json(
          channel == '86'
              ? {'data': <Object?>[]}
              : {
                  'data': [
                    {
                      'type': 1,
                      'data': {
                        'id_str': '2',
                        'title': 'Live dos',
                        'user_count': 5,
                        'owner': {'unique_id': 'dos', 'nickname': 'Dos'},
                        'cover': {'url_list': <String>[]},
                      },
                    },
                  ],
                },
        );
      });
    final entries = await browseTikTokLiveSection(
      const StreamingSource(
        name: 'TikTok Live',
        kind: StreamingSourceKind.tiktok,
        baseUrl: 'https://www.tiktok.com/live',
      ),
      StreamingBrowseMode.newStreams,
      dio: dio,
    );
    expect(channels, ['86', '42']);
    expect(entries.single.title, 'Live dos');
    expect(entries.single.isLive, isTrue);
  });
}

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

ResponseBody _json(Object? body) => ResponseBody.fromString(
  jsonEncode(body),
  200,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);
