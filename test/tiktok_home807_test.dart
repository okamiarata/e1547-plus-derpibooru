import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §807 TikTok Video Home signed in «without cards»:
/// /foryou is an SPA shell with zero /@user/video
/// hrefs; the videos live in the embedded
/// rehydration JSON itemList. Parse that state for
/// every TikTok section sharing the scrape.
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

String _page(List<Object?> items) {
  final state = {
    '__DEFAULT_SCOPE__': {
      'webapp.foryou.video': {'itemList': items},
    },
  };
  return '<html><body><script '
      'id="__UNIVERSAL_DATA_FOR_REHYDRATION__" '
      'type="application/json">${jsonEncode(state)}</script>'
      '</body></html>';
}

Map<String, Object?> _item(String id, String user, String desc) => {
  'id': id,
  'desc': desc,
  'author': {'id': '9$id', 'uniqueId': user, 'nickname': user},
  'video': {
    'id': id,
    'cover': 'https://p16-sign.tiktokcdn.com/cover-$id.jpg',
    'originCover': 'https://p16-sign.tiktokcdn.com/origin-$id.jpg',
  },
};

void main() {
  setUpAll(() async {
    await AppInfo.initializeMock(
      developer: 'test',
      github: null,
      forkGithub: null,
      discord: null,
      website: null,
      kofi: null,
      email: null,
      forumTopicId: null,
      appName: 'FluffyHoofs',
      packageName: 'net.e1547',
      version: '0.0.0',
      buildNumber: '0',
    );
  });

  const source = StreamingSource(
    name: 'TikTok Video',
    kind: StreamingSourceKind.tiktok,
    baseUrl: 'https://www.tiktok.com/foryou',
    secret: 'sessionid=abc',
  );

  test('§807 embedded itemList becomes real video cards', () {
    final entries = parseStreamingDefinedCards(
      _page([
        _item('7312345678901234567', 'furryartist', 'drawing a wolf'),
        _item('7312345678901234568', 'other', ''),
        _item('7312345678901234567', 'furryartist', 'dupe'),
        {
          'id': 'x',
          'author': {'uniqueId': 'bad'},
          'video': {},
        },
      ]),
      source,
      'https://www.tiktok.com/foryou',
    );
    expect(entries, hasLength(2));
    expect(
      entries.first.url,
      'https://www.tiktok.com/@furryartist/video/7312345678901234567',
    );
    expect(entries.first.title, 'drawing a wolf');
    expect(entries.first.author, 'furryartist');
    expect(entries.first.thumbnailUrl, contains('cover-'));
    expect(entries.first.isLive, isFalse);
    expect(entries.last.title, '@other');
  });

  test('§807 Home browse signed in returns the cards', () async {
    final fake = _Fake(
      (_) => ResponseBody.fromString(
        _page([_item('7312345678901234569', 'someone', 'hello')]),
        200,
        headers: {
          Headers.contentTypeHeader: ['text/html'],
        },
      ),
    );
    final dio = Dio()..httpClientAdapter = fake;
    final entries = await browseStreamingDefinedSection(
      source,
      StreamingBrowseMode.newStreams,
      dio: dio,
    );
    expect(entries, hasLength(1));
    expect(entries.single.author, 'someone');
    expect(fake.requests.single.uri.path, '/foryou');
    expect(fake.requests.single.headers['Cookie'], contains('sessionid=abc'));
  });

  test('§807 empty shell signed in does not blame session', () async {
    final fake = _Fake(
      (_) => ResponseBody.fromString(
        '<html><body>shell</body></html>',
        200,
        headers: {
          Headers.contentTypeHeader: ['text/html'],
        },
      ),
    );
    final dio = Dio()..httpClientAdapter = fake;
    await expectLater(
      browseStreamingDefinedSection(
        source,
        StreamingBrowseMode.newStreams,
        dio: dio,
      ),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          allOf(contains('saved session'), contains('HAR')),
        ),
      ),
    );
  });
}
