import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

// §1444 (Okami 2027-01-02 01:59 CST): Pony.fm guest
// Home answered 409. HAR catalogue requests carry
// X-Inertia-Version; the client never sent it.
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
    if (requestStream != null) await requestStream.drain<void>();
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _body(String body, int status, String type) =>
    ResponseBody.fromString(
      body,
      status,
      headers: {
        Headers.contentTypeHeader: [type],
      },
    );

String _html(String version) =>
    '<script data-page="app" type="application/json">'
    '${jsonEncode({'component': 'home/index', 'props': <String, Object?>{}, 'version': version})}'
    '</script>';

Map<String, Object?> _props(String version) => {
  'props': {
    'tracks': [
      {
        'id': 1,
        'title': 'Guest Song',
        'user': {'name': 'Artist', 'url': 'https://pony.fm/artist'},
        'genre': {'name': 'Electronic'},
        'covers': {'normal': 'https://pony.fm/i1/normal.jpg'},
        'streams': {'mp3': 'https://pony.fm/t1/stream.mp3'},
      },
    ],
  },
  'version': version,
};

void main() {
  const guest = StreamingSource(
    name: 'Pony.fm',
    kind: StreamingSourceKind.ponyFm,
    baseUrl: 'https://pony.fm',
  );
  setUp(ponyFmResetInertiaVersionForTest);

  test('guest bootstraps Inertia version, no cookie', () async {
    final fake = _Fake((o) {
      if (o.uri.path == '/') return _body(_html('v1'), 200, 'text/html');
      if (o.headers['X-Inertia-Version'] != 'v1') {
        return _body('', 409, 'text/html');
      }
      return _body(jsonEncode(_props('v1')), 200, 'application/json');
    });
    final dio = Dio()..httpClientAdapter = fake;
    final home = await browseStreamingDefinedSection(
      guest,
      StreamingBrowseMode.newStreams,
      dio: dio,
    );
    expect(home.single.title, 'Guest Song');
    expect(fake.requests.map((r) => r.uri.path), ['/', '/tracks']);
    expect(fake.requests.last.headers['X-Inertia-Version'], 'v1');
    expect(fake.requests.last.headers.containsKey('Cookie'), isFalse);
  });

  test('409 relearns rotated version and retries once', () async {
    int boots = 0;
    final fake = _Fake((o) {
      if (o.uri.path == '/') {
        boots++;
        return _body(_html(boots == 1 ? 'old' : 'new'), 200, 'text/html');
      }
      if (o.headers['X-Inertia-Version'] != 'new') {
        return _body('', 409, 'text/html');
      }
      return _body(jsonEncode(_props('new')), 200, 'application/json');
    });
    final dio = Dio()..httpClientAdapter = fake;
    final home = await browseStreamingDefinedSection(
      guest,
      StreamingBrowseMode.newStreams,
      dio: dio,
    );
    expect(home, hasLength(1));
    expect(boots, 2);
    expect(fake.requests.where((r) => r.uri.path == '/tracks'), hasLength(2));
  });
}
