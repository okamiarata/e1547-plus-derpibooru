// §848 (Okami 2026-12-21 12:44 CST, HAR kick-home
// comprimido): Home's real route is
// web.kick.com/api/v1/recommendations/livestreams/list
// ?limit=24&display_language=es (+ cursor pagination),
// not the guessed /api/v1/livestreams?sort=… that kept
// answering 403 (§803/§827/§840).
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

ResponseBody _json(Object? body, {int status = 200}) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

// HAR shape: data.livestreams[] + data.pagination.
Map<String, Object?> _harHome() => {
  'data': {
    'livestreams': [
      {
        'id': 'stream-1',
        'title': 'En vivo ahora',
        'viewer_count': 145,
        'language': 'es',
        'is_mature': false,
        'category': {'id': 1, 'name': 'Just Chatting', 'slug': 'just-chatting'},
        'channel': {
          'id': 4557046,
          'slug': 'canal',
          'username': 'Canal',
          'profile_pic': 'https://files.kick.com/avatar.webp',
        },
        'thumbnail': {
          'src':
              'https://web.kick.com/api/v1/channels/4557046/thumbnail.jpeg?height=720',
        },
      },
    ],
    'pagination': {'next_cursor': 'cursor-2'},
  },
  'message': 'ok',
};

void main() {
  const source = StreamingSource(
    name: 'Kick',
    kind: StreamingSourceKind.kick,
    baseUrl: 'https://kick.com/browse',
    secret: 'session=abc',
  );

  test('Home asks the HAR recommendations route first', () async {
    final _Fake fake = _Fake((_) => _json(_harHome()));
    final List<StreamingEntry> live = await browseStreamingSource(
      source,
      dio: Dio()..httpClientAdapter = fake,
    );
    expect(fake.requests, hasLength(1));
    final RequestOptions req = fake.requests.single;
    expect(
      req.uri.toString(),
      'https://web.kick.com/api/v1/recommendations/livestreams/list'
      '?limit=24&display_language=es',
    );
    expect(req.headers['Referer'], 'https://kick.com/');
    expect(req.headers['Origin'], 'https://kick.com');
    expect(req.headers['x-app-platform'], 'web');
    expect(req.headers['Cache-Control'], 'max-age=0');
    expect(req.headers['sec-fetch-site'], 'same-site');
    expect(live.single.url, 'https://kick.com/canal');
    expect(live.single.author, 'Canal');
    expect(live.single.category, 'Just Chatting');
    expect(live.single.isLive, isTrue);
    expect(
      live.single.thumbnailUrl,
      contains('/channels/4557046/thumbnail.jpeg'),
    );
    expect(live.single.avatarUrl, 'https://files.kick.com/avatar.webp');
  });

  test('empty recommendations falls back, never fakes empty', () async {
    final _Fake fake = _Fake(
      (options) => options.uri.path.contains('recommendations')
          ? _json({'error': 'bot'}, status: 403)
          : _json(_harHome()),
    );
    final List<StreamingEntry> live = await browseStreamingSource(
      source,
      dio: Dio()..httpClientAdapter = fake,
    );
    expect(live.single.author, 'Canal');
    // Session + guest retry on the HAR route, then the
    // old guessed route as fallback only.
    expect(
      fake.requests.map((r) => r.uri.path),
      contains('/api/v1/livestreams'),
    );
    expect(
      fake.requests.first.uri.path,
      '/api/v1/recommendations/livestreams/list',
    );
  });
}
