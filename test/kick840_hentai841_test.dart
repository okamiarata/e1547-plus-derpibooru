import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/shared/data/website_document.dart';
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

void main() {
  tearDown(() {
    websiteDocumentReader = null;
    websiteJsonFetcher = null;
  });

  group('§840 Kick 403 even guest', () {
    const source = StreamingSource(
      name: 'Kick',
      kind: StreamingSourceKind.kick,
      baseUrl: 'https://kick.com/browse',
      secret: 'session=abc',
    );

    test('WebView XHR carries x-app-platform and retries', () async {
      int passes = 0;
      websiteJsonFetcher =
          ({required pageUrl, required url, headers = const {}}) async {
            passes++;
            expect(pageUrl, 'https://kick.com/');
            expect(headers['x-app-platform'], 'web');
            if (passes == 1) {
              throw UnsupportedError('error:status:403');
            }
            return jsonEncode({
              'data': [
                {'slug': 'canal', 'username': 'canal', 'title': 'Vivo'},
              ],
            });
          };
      final _Fake fake = _Fake((_) => _json({'error': 'bot'}, status: 403));
      final Response<Object?> response = await kickPublicGet(
        source,
        'https://web.kick.com/api/v1/livestreams',
        referer: 'https://kick.com/',
        queryParameters: {'limit': 24, 'display_language': 'es'},
        dio: Dio()..httpClientAdapter = fake,
      );
      expect(response.statusCode, 200);
      expect(passes, 2);
      expect(
        parseKickLivestreams(response.data, source).single.author,
        'canal',
      );
    });

    test('fetchJson polls past challenge and sends headers', () {
      final String src = File(
        'lib/post/data/furaffinity_web.dart',
      ).readAsStringSync();
      expect(src, contains('Map<String, String> headers = const {}'));
      expect(src, contains('Object.assign'));
      expect(src, contains("html.indexOf('web.kick.com')"));
      expect(src, contains('challenged()'));
    });
  });

  group('§841 Hentai Haven loaded, then 403', () {
    const source = StreamingSource(
      name: 'Hentai Haven',
      kind: StreamingSourceKind.hentaiHaven,
      baseUrl: 'https://hentaihaven.xxx',
      secret: 'session=abc',
      nsfw: true,
    );
    const String home =
        '<a href="/watch/alpha-series/">'
        '<img src="https://img.hentaihaven.xxx/a.jpg" '
        'alt="Alpha Series"></a>';

    test('document reader second pass after interstitial', () async {
      int passes = 0;
      websiteDocumentReader = ({required host, required url}) async {
        passes++;
        return passes == 1
            ? '<title>Just a moment...</title>_cf_chl challenge-platform'
            : home;
      };
      final _Fake fake = _Fake((_) => ResponseBody.fromString('blocked', 403));
      final List<StreamingEntry> entries = await browseStreamingDefinedSection(
        source,
        StreamingBrowseMode.newStreams,
        dio: Dio()..httpClientAdapter = fake,
      );
      expect(passes, 2);
      expect(entries.map((e) => e.title), contains('Alpha Series'));
    });

    test('JSON twin second pass after failure', () async {
      int passes = 0;
      websiteJsonFetcher =
          ({required pageUrl, required url, headers = const {}}) async {
            passes++;
            if (passes == 1) throw UnsupportedError('error:status:403');
            return jsonEncode({
              'genres': [
                {'name': 'Yuri', 'slug': 'yuri', 'count': 6},
                {'name': 'Futanari', 'slug': 'futanari', 'count': 10},
              ],
            });
          };
      final _Fake fake = _Fake((_) => ResponseBody.fromString('blocked', 403));
      final List<StreamingEntry> entries = await browseStreamingDefinedSection(
        source,
        StreamingBrowseMode.categories,
        dio: Dio()..httpClientAdapter = fake,
      );
      expect(passes, 2);
      expect(entries.map((e) => e.title), contains('Yuri'));
    });
  });
}
