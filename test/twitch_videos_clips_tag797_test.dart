import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAdapter implements HttpClientAdapter {
  final List<String> urls = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final String url = options.uri.toString();
    urls.add(url);
    final Object body = url.contains('search/categories')
        ? {
            'data': [
              {'id': '509658', 'name': 'Furry'},
            ],
          }
        : url.contains('helix/videos')
        ? {
            'data': [
              {
                'id': '1',
                'title': 'VOD furry',
                'url': 'https://www.twitch.tv/videos/1',
                'user_name': 'canal',
              },
            ],
          }
        : {
            'data': [
              {
                'id': 'clip1',
                'title': 'Clip furry',
                'url': 'https://clips.twitch.tv/clip1',
                'broadcaster_name': 'canal',
              },
            ],
          };
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  const source = StreamingSource(
    name: 'Twitch',
    kind: StreamingSourceKind.twitch,
    baseUrl: 'https://www.twitch.tv',
    secret: 'token-redacted',
  );

  test('§797 Videos search filters by tag/category, not channels', () async {
    final adapter = _FakeAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    final entries = await searchTwitchVideosClips(
      source,
      'furry',
      videos: true,
      dio: dio,
    );
    expect(entries.single.title, 'VOD furry');
    expect(adapter.urls.first, contains('search/categories'));
    expect(adapter.urls.last, contains('helix/videos'));
    expect(adapter.urls.last, contains('game_id=509658'));
    expect(adapter.urls.any((u) => u.contains('search/channels')), isFalse);
  });

  test('§797 Clips search filters by tag/category', () async {
    final adapter = _FakeAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    final entries = await searchTwitchVideosClips(
      source,
      'tag:furry',
      videos: false,
      dio: dio,
    );
    expect(entries.single.title, 'Clip furry');
    expect(adapter.urls.last, contains('helix/clips'));
  });
}
