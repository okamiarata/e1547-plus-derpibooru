import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §783 (Okami 2026-12-20 01:06 CST, corrected 01:07:
/// AnimeOnsen, not Hentai Haven): Home 403 signed in
/// and guest, and the embedded sign-in stayed black.
/// The saved cf_clearance was issued to the capture
/// WebView's old (non-browser) agent; replaying it
/// under the Chrome agent is what Cloudflare rejects,
/// and that same agent left the sign-in page black.
/// Capture now uses the browser agent browse sends,
/// and a saved clearance retries under its own agent
/// before ever dropping to guest.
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

ResponseBody _json(Object data, {int status = 200}) => ResponseBody.fromString(
  jsonEncode(data),
  status,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

const _index = {
  'content': [
    {
      'content_id': 'jXbGqb07Ne3OVlHV',
      'content_title_en': 'Beastars',
      'total_episodes': 12,
    },
  ],
};

const _source = StreamingSource(
  name: 'AnimeOnsen',
  kind: StreamingSourceKind.animeonsen,
  baseUrl: 'https://www.animeonsen.xyz',
  secret: 'session=abc; cf_clearance=xyz',
);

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

  test('§783 clearance replays under the capture agent', () async {
    final fake = _Fake(
      (options) =>
          options.headers['User-Agent'] == AppInfo.instance.userAgent &&
              '${options.headers['Cookie'] ?? ''}'.contains('cf_clearance=')
          ? _json(_index)
          : _json({'error': 'blocked'}, status: 403),
    );
    final dio = Dio()..httpClientAdapter = fake;
    final entries = await browseStreamingDefinedSection(
      _source,
      StreamingBrowseMode.newStreams,
      dio: dio,
    );
    expect(entries.single.title, 'Beastars');
    // §868: index + spotlight, each replaying.
    expect(fake.requests, hasLength(4));
    expect(
      fake.requests.last.headers['User-Agent'],
      AppInfo.instance.userAgent,
    );
    expect(fake.requests.last.headers['Cookie'], contains('cf_clearance='));
  });

  test('§783 still blocked: honest, session not blamed', () async {
    final fake = _Fake((_) => _json({'error': 'blocked'}, status: 403));
    final dio = Dio()..httpClientAdapter = fake;
    await expectLater(
      browseStreamingDefinedSection(
        _source,
        StreamingBrowseMode.newStreams,
        dio: dio,
      ),
      throwsA(
        predicate(
          (Object e) =>
              '$e'.contains('even as guest') && '$e'.contains('not blamed'),
        ),
      ),
    );
    // Session (Chrome agent), session (capture agent),
    // then guest — in that order.
    expect(fake.requests, hasLength(3));
    expect(fake.requests.last.headers.containsKey('Cookie'), isFalse);
  });
}
