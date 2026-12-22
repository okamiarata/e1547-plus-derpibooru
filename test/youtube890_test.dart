import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/shared/data/website_document.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

class _Fake implements HttpClientAdapter {
  _Fake(this.handler);
  final FutureOr<ResponseBody> Function(RequestOptions options) handler;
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

Map<String, Object?> _card(String title) => {
  'contents': [
    {
      'lockupViewModel': {
        'contentId': 'abcdefghijk',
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

Map<String, Object?> _loggedOut() => {
  'responseContext': {
    'mainAppWebResponseContext': {'loggedOut': true},
  },
  'contents': [
    {
      'richSectionRenderer': {
        'content': {
          'feedNudgeRenderer': {
            'title': {
              'runs': [
                {'text': 'Busca algo para comenzar'},
              ],
            },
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
  secret: 'SAPISID=testvalue; SID=x',
);

void main() {
  tearDown(() => websiteJsonPoster = null);

  test('§890 signed Dio first: poster never paid on success', () async {
    int posterCalls = 0;
    websiteJsonPoster =
        ({
          required String pageUrl,
          required String url,
          required String body,
          bool csrfTokenFromPage = false,
          Map<String, String> headers = const {},
        }) async {
          posterCalls++;
          // The §889 hang: a poster that never answers
          // in time must not gate a signed success.
          await Future<void>.delayed(const Duration(seconds: 30));
          return jsonEncode(_loggedOut());
        };
    final fake = _Fake((_) => _json(_card('Firmado')));
    final Object? data = await youTubeInnertubePost(_source, 'browse', {
      'browseId': 'FEwhat_to_watch',
    }, dio: Dio()..httpClientAdapter = fake);
    expect(parseYouTubeInnertubeCards(data, _source).single.title, 'Firmado');
    expect(posterCalls, 0);
    expect(fake.requests, hasLength(1));
  });

  test('§890 signed loggedOut falls back to poster once', () async {
    int posterCalls = 0;
    websiteJsonPoster =
        ({
          required String pageUrl,
          required String url,
          required String body,
          bool csrfTokenFromPage = false,
          Map<String, String> headers = const {},
        }) async {
          posterCalls++;
          return jsonEncode(_card('WebView'));
        };
    final fake = _Fake((_) => _json(_loggedOut()));
    final Object? data = await youTubeInnertubePost(_source, 'browse', {
      'browseId': 'FEwhat_to_watch',
    }, dio: Dio()..httpClientAdapter = fake);
    expect(parseYouTubeInnertubeCards(data, _source).single.title, 'WebView');
    expect(posterCalls, 1);
    expect(fake.requests, hasLength(1));
  });

  test('§890 Dio leg is bounded by the overall timeout', () async {
    final fake = _Fake((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      return _json(_card('Tarde'));
    });
    await expectLater(
      youTubeInnertubePost(
        _source,
        'browse',
        {'browseId': 'FEwhat_to_watch'},
        dio: Dio()..httpClientAdapter = fake,
        timeout: const Duration(milliseconds: 50),
      ),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('§890 Home empty chain asks browse once, document once', () async {
    final fake = _Fake((options) {
      if (options.uri.path.contains('/youtubei/v1/browse')) {
        return _json(_loggedOut());
      }
      return ResponseBody.fromString('<html>shell</html>', 200);
    });
    final entries = await browseYouTubeSection(
      _source,
      StreamingBrowseMode.newStreams,
      dio: Dio()..httpClientAdapter = fake,
    );
    expect(entries, isEmpty);
    final int browses = fake.requests
        .where((r) => r.uri.path.contains('/youtubei/v1/browse'))
        .length;
    final int documents = fake.requests
        .where((r) => !r.uri.path.contains('/youtubei/'))
        .length;
    expect(browses, 1, reason: 'no duplicate FEwhat_to_watch retry');
    expect(documents, 1);
  });
}
