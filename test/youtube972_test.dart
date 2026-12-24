import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/shared/data/video_embed.dart';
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

Map<String, Object?> _card(String id, String title) => {
  'contents': [
    {
      'lockupViewModel': {
        'contentId': id,
        'contentType': 'LOCKUP_CONTENT_TYPE_VIDEO',
        'metadata': {
          'lockupMetadataViewModel': {
            'title': {'content': title},
          },
        },
      },
    },
  ],
};

const StreamingSource _source = StreamingSource(
  name: 'YouTube',
  kind: StreamingSourceKind.youtube,
  baseUrl: 'https://www.youtube.com',
  secret: 'SAPISID=abc; SID=def',
  authKind: 'web',
);

void main() {
  test('§972 Mix folder lists videos via next, no API key card', () async {
    final fake = _Fake((options) => _json(_card('abcdefghijk', 'Mix video')));
    final dio = Dio()..httpClientAdapter = fake;
    final entries = await browseStreamingSource(
      _source,
      path: 'https://www.youtube.com/playlist?list=RDabcdefghijk',
      dio: dio,
    );
    expect(entries.single.title, 'Mix video');
    expect(entries.single.url, contains('watch?v=abcdefghijk'));
    expect(fake.requests.single.uri.path, contains('/youtubei/v1/next'));
    expect(jsonEncode(fake.requests.single.data), contains('RDabcdefghijk'));
  });

  test('§972 playlist and channel folders browse their own URL', () async {
    final fake = _Fake((options) => _json(_card('abcdefghijk', 'Video')));
    final dio = Dio()..httpClientAdapter = fake;
    final playlist = await browseStreamingSource(
      _source,
      path: 'https://www.youtube.com/playlist?list=PLxyz',
      dio: dio,
    );
    expect(playlist.single.title, 'Video');
    expect(jsonEncode(fake.requests.last.data), contains('VLPLxyz'));
    final channel = await browseStreamingSource(
      _source,
      path: 'https://www.youtube.com/channel/UCabcdefghijklmnopqrstuv',
      dio: dio,
    );
    expect(channel.single.title, 'Video');
    expect(
      jsonEncode(fake.requests.last.data),
      contains('UCabcdefghijklmnopqrstuv'),
    );
  });

  test('§972 embed wrapper: no top-level YouTube embed (Error 153)', () {
    expect(
      embeddedPlayerUrlFor('https://www.youtube.com/watch?v=abcdefghijk'),
      'https://www.youtube.com/embed/abcdefghijk',
    );
    expect(
      embeddedPlayerUrlFor('https://www.youtube.com/shorts/abcdefghijk'),
      'https://www.youtube.com/embed/abcdefghijk',
    );
    expect(
      embeddedPlayerNeedsIframeWrapper(
        'https://www.youtube.com/watch?v=abcdefghijk',
      ),
      isTrue,
    );
    final String html = embeddedIframePlayerHtml(
      'https://www.youtube.com/embed/abcdefghijk',
    );
    expect(html, contains('<iframe src="https://www.youtube.com/embed/'));
    // Loopback wrapper may reach itself and the embed host only.
    expect(
      desktopEmbedNavigationAllowed(
        pageUrl: 'https://www.youtube.com/watch?v=abcdefghijk',
        launchUrl: 'http://127.0.0.1:1234/',
        requestUrl: 'https://www.youtube.com/embed/abcdefghijk',
      ),
      isTrue,
    );
    expect(
      desktopEmbedNavigationAllowed(
        pageUrl: 'https://www.youtube.com/watch?v=abcdefghijk',
        launchUrl: 'http://127.0.0.1:1234/',
        requestUrl: 'https://example.com/',
      ),
      isFalse,
    );
  });
}
