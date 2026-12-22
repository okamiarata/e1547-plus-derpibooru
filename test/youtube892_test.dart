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
};

const StreamingSource _source = StreamingSource(
  name: 'YouTube',
  kind: StreamingSourceKind.youtube,
  baseUrl: 'https://www.youtube.com',
  secret: 'SAPISID=testvalue; LOGIN_INFO=x; SID=y',
);

void main() {
  tearDown(() => websiteJsonPoster = null);

  test('§892 Dio leg carries the HAR XHR shape', () async {
    final fake = _Fake((_) => _json(_card('HAR')));
    await youTubeInnertubePost(_source, 'browse', {
      'browseId': 'FEwhat_to_watch',
    }, dio: Dio()..httpClientAdapter = fake);
    final Map<String, dynamic> headers = fake.requests.single.headers;
    expect(headers['X-Goog-AuthUser'], '0');
    expect(headers['X-Origin'], 'https://www.youtube.com');
    expect(headers['X-YouTube-Bootstrap-Logged-In'], 'true');
    expect(headers['X-YouTube-Client-Name'], '1');
    expect('${headers['User-Agent']}', contains('X11; Linux x86_64'));
    expect('${headers['User-Agent']}', isNot(contains('Mobile')));
    expect('${headers['Authorization']}', startsWith('SAPISIDHASH '));
  });

  test('§892 poster leg receives the HAR site headers', () async {
    Map<String, String>? seen;
    websiteJsonPoster =
        ({
          required String pageUrl,
          required String url,
          required String body,
          bool csrfTokenFromPage = false,
          Map<String, String> headers = const {},
        }) async {
          seen = headers;
          return jsonEncode(_card('WebView'));
        };
    final fake = _Fake((_) => _json(_loggedOut()));
    final Object? data = await youTubeInnertubePost(_source, 'browse', {
      'browseId': 'FEwhat_to_watch',
    }, dio: Dio()..httpClientAdapter = fake);
    expect(parseYouTubeInnertubeCards(data, _source).single.title, 'WebView');
    expect(seen?['X-Goog-AuthUser'], '0');
    expect(seen?['X-YouTube-Bootstrap-Logged-In'], 'true');
    expect(seen?['X-Origin'], 'https://www.youtube.com');
  });

  test('§892 capture origins: YouTube wins over Google', () {
    final List<String> origins = streamingCaptureOrigins(
      url:
          'https://accounts.google.com/ServiceLogin'
          '?service=youtube&continue=https%3A%2F%2Fm.youtube.com%2F',
      extraOrigins: const [
        'https://m.youtube.com/',
        'https://www.youtube.com/',
      ],
    );
    expect(origins.first, 'https://m.youtube.com/');
    expect(origins[1], 'https://www.youtube.com/');
    expect(origins.last, contains('accounts.google.com'));
    // The merged secret keeps the youtube.com value
    // for duplicate names, Google only fills gaps.
    final Map<String, String> merged = mergeStreamingCaptureCookies([
      {'SAPISID': 'youtube-value', 'LOGIN_INFO': 'x'},
      {'SAPISID': 'google-value', 'SID': 'y'},
    ]);
    expect(merged['SAPISID'], 'youtube-value');
    expect(merged['SID'], 'y');
  });

  test('§892 other sources keep sign-in host first (§808)', () {
    final List<String> origins = streamingCaptureOrigins(
      url: 'https://kick.com/',
      extraOrigins: const ['https://web.kick.com/'],
    );
    expect(origins.first, 'https://kick.com/');
    expect(origins.last, 'https://web.kick.com/');
  });
}
