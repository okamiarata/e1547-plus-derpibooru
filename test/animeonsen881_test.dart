import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/shared/data/website_document.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

class _Fake implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode({'error': 'unauthorized'}),
      401,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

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

  tearDown(() => websiteJsonFetcher = null);

  const source = StreamingSource(
    name: 'AnimeOnsen',
    kind: StreamingSourceKind.animeonsen,
    baseUrl: 'https://www.animeonsen.xyz',
    secret: 'session=abc; __fluffy_bearer=tokentokentoken123456',
    authKind: 'web',
  );

  test('§881 headers carry the HAR browser shape', () {
    final headers = animeOnsenHeaders(source);
    expect(headers['Accept'], 'application/json, text/plain, */*');
    expect(headers['sec-fetch-dest'], 'empty');
    expect(headers['sec-fetch-mode'], 'cors');
    expect(headers['sec-fetch-site'], 'same-site');
    expect(headers['sec-ch-ua-mobile'], '?1');
    expect(headers['sec-ch-ua-platform'], '"Android"');
    expect(headers['Authorization'], startsWith('Bearer '));
  });

  test('§881 401 session+guest falls back to WebView XHR', () async {
    final fake = _Fake();
    final dio = Dio()..httpClientAdapter = fake;
    final List<String> fetched = [];
    websiteJsonFetcher =
        ({required pageUrl, required url, headers = const {}}) async {
          fetched.add(url);
          expect(pageUrl, 'https://www.animeonsen.xyz/');
          expect(headers['Authorization'], startsWith('Bearer '));
          return jsonEncode({
            'content': [
              {
                'content_id': 'abc123',
                'content_title_en': 'Beastars',
                'total_episodes': 12,
              },
            ],
          });
        };
    final entries = await fetchAnimeOnsenHome(source, dio: dio);
    expect(entries.single.title, 'Beastars');
    expect(fetched.first, contains('/v4/content/index?start=0'));
    // Dio tried session then guest before the WebView.
    expect(fake.requests.length, greaterThanOrEqualTo(2));
  });

  test('§881 every AnimeOnsen request passes its URL', () {
    final String data = File(
      'lib/studio/data/streaming_sources.dart',
    ).readAsStringSync();
    final int start = data.indexOf(
      'Future<List<StreamingEntry>> '
      '_browseAnimeOnsen',
    );
    final String section = data.substring(start, start + 9000);
    expect('url:'.allMatches(section).length, greaterThanOrEqualTo(5));
    expect(section, contains('postBody:'));
  });
}
