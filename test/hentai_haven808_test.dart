import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/shared/data/website_document.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

StreamingSource _src({String secret = 'session=abc'}) => StreamingSource(
  name: 'Hentai Haven',
  kind: StreamingSourceKind.hentaiHaven,
  baseUrl: 'https://hentaihaven.xxx',
  secret: secret,
  nsfw: true,
);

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

ResponseBody _body(String text, {int status = 200}) => ResponseBody.fromString(
  text,
  status,
  headers: {
    Headers.contentTypeHeader: ['text/html; charset=utf-8'],
  },
);

const String _home =
    '<a href="/watch/alpha-series/">'
    '<img src="https://img.hentaihaven.xxx/a.jpg" alt="Alpha Series"></a>';

void main() {
  tearDown(() {
    websiteDocumentReader = null;
    websiteJsonFetcher = null;
  });

  group('§808 Hentai Haven Cloudflare wall', () {
    test('403 session and guest: Home reads via WebView', () async {
      websiteDocumentReader = ({required host, required url}) async {
        expect(host, 'https://hentaihaven.xxx/');
        return _home;
      };
      final _Fake fake = _Fake((_) => _body('blocked', status: 403));
      final List<StreamingEntry> entries = await browseStreamingDefinedSection(
        _src(),
        StreamingBrowseMode.newStreams,
        dio: Dio()..httpClientAdapter = fake,
      );
      expect(entries.map((e) => e.title), contains('Alpha Series'));
    });

    test('challenge page from WebView is not content', () async {
      websiteDocumentReader = ({required host, required url}) async =>
          '<title>Just a moment...</title>_cf_chl challenge-platform';
      final _Fake fake = _Fake((_) => _body('blocked', status: 403));
      await expectLater(
        browseStreamingDefinedSection(
          _src(),
          StreamingBrowseMode.newStreams,
          dio: Dio()..httpClientAdapter = fake,
        ),
        throwsA(predicate((Object e) => '$e'.contains('bot check'))),
      );
      expect(adultHtmlIsChallenge(_home), isFalse);
    });

    test('Categories JSON falls back to WebView XHR on 403', () async {
      websiteJsonFetcher =
          ({required pageUrl, required url, headers = const {}}) async {
            expect(url, contains('/api/random/'));
            return jsonEncode({
              'genres': [
                {'name': 'Futanari', 'slug': 'futanari', 'count': 10},
                {'name': 'Yuri', 'slug': 'yuri', 'count': 6},
              ],
            });
          };
      final _Fake fake = _Fake((_) => _body('blocked', status: 403));
      final List<StreamingEntry> entries = await browseStreamingDefinedSection(
        _src(),
        StreamingBrowseMode.categories,
        dio: Dio()..httpClientAdapter = fake,
      );
      expect(entries.length, 2);
      expect(entries.every((e) => e.isFolder), isTrue);
    });

    test('capture merge: main host clearance wins over cms', () {
      final Map<String, String> merged = mergeStreamingCaptureCookies([
        {'cf_clearance': 'main', 'session': 's'},
        {'cf_clearance': 'cms', '__cf_bm': 'bm'},
      ]);
      expect(merged['cf_clearance'], 'main');
      expect(merged['__cf_bm'], 'bm');
      expect(merged['session'], 's');
    });
  });
}
