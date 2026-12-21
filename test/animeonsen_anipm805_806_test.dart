import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §805 AnimeOnsen 401 signed in + guest: the API
/// needs the Bearer token the SPA keeps in Web
/// Storage; capture stored only cookies, so browse
/// never sent it. §806 AniPM Episodes: /latest is an
/// SPA shell; cards come from the guest catalogue
/// API (newest series, latest episode each), and
/// routeId now ends -<seriesId>.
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

  test('§805 captured token rides as Authorization, not cookie', () {
    const token = 'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.signaturepart';
    final secret = animeOnsenWebSessionSecret('session=abc', {
      'access_token': token,
    });
    expect(secret, contains('__fluffy_bearer=$token'));
    const source = StreamingSource(
      name: 'AnimeOnsen',
      kind: StreamingSourceKind.animeonsen,
      baseUrl: 'https://www.animeonsen.xyz',
    );
    final headers = animeOnsenHeaders(source.copyWith(secret: secret));
    expect(headers['Authorization'], 'Bearer $token');
    expect(headers['Cookie'], 'session=abc');
    expect(headers['Cookie'], isNot(contains('__fluffy_bearer')));
    // Guest retry drops both.
    final guest = animeOnsenHeaders(
      source.copyWith(secret: secret),
      withSession: false,
    );
    expect(guest.containsKey('Authorization'), isFalse);
    expect(guest.containsKey('Cookie'), isFalse);
  });

  test('§805 browse sends Bearer and loads Home', () async {
    final fake = _Fake(
      (options) =>
          '${options.headers['Authorization'] ?? ''}'.startsWith('Bearer ')
          ? _json({
              'content': [
                {
                  'content_id': 'abc123',
                  'content_title_en': 'Beastars',
                  'total_episodes': 12,
                },
              ],
            })
          : _json({'error': 'unauthorized'}, status: 401),
    );
    final dio = Dio()..httpClientAdapter = fake;
    const source = StreamingSource(
      name: 'AnimeOnsen',
      kind: StreamingSourceKind.animeonsen,
      baseUrl: 'https://www.animeonsen.xyz',
      secret: 'session=abc; __fluffy_bearer=tokentokentoken123456',
      authKind: 'web',
    );
    final entries = await browseStreamingDefinedSection(
      source,
      StreamingBrowseMode.newStreams,
      dio: dio,
    );
    expect(entries.single.title, 'Beastars');
    // §868: spotlight + index, both with Bearer.
    expect(fake.requests, hasLength(2));
  });

  test('§806 AniPM Episodes from catalogue API, latest each', () async {
    final fake = _Fake((options) {
      final String url = options.uri.toString();
      if (url.contains('/api/anime/catalog')) {
        return _json({
          'items': [
            {
              'id': 1205907,
              'title': 'Huo Wang',
              'poster': '/api/anime/cover?key=x',
              'routeId': 'huo-wang-205907',
              'subCount': 5,
            },
            {
              'id': 8841,
              'title': 'Old Shape',
              'poster': '/api/anime/cover?key=y',
              'routeId': 'old-shape-8841-abc123',
              'subCount': 2,
            },
          ],
        });
      }
      if (url.contains('/api/anime/series/205907')) {
        return _json({
          'id': 205907,
          'title': 'Huo Wang',
          'poster': '/api/anime/cover?key=x',
          'episodes': [
            {
              'number': 1,
              'title': 'Episode 1',
              'routeId': 'e2.aaa',
              'sub': true,
            },
            {'number': 5, 'title': 'To Live', 'routeId': 'e2.bbb', 'sub': true},
          ],
        });
      }
      if (url.contains('/api/anime/series/8841')) {
        return _json({
          'id': 8841,
          'title': 'Old Shape',
          'episodes': [
            {'number': 2, 'title': '', 'routeId': 'e2.ccc', 'sub': true},
          ],
        });
      }
      return _json({'error': 'nope'}, status: 404);
    });
    final dio = Dio()..httpClientAdapter = fake;
    const source = StreamingSource(
      name: 'AniPM',
      kind: StreamingSourceKind.anipm,
      baseUrl: 'https://anipm.pk',
    );
    final entries = await browseStreamingDefinedSection(
      source,
      StreamingBrowseMode.newStreams,
      dio: dio,
      urlOverride: 'https://anipm.pk/latest',
    );
    expect(entries, hasLength(2));
    expect(entries.first.title, contains('Episode 5'));
    expect(entries.first.url, contains('?ep=e2.bbb'));
    expect(entries.first.isFolder, isFalse);
    expect(entries.last.title, contains('Episode 2'));
  });
}
