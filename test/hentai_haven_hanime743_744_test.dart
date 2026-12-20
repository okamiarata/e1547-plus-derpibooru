import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

StreamingSource _src(
  StreamingSourceKind kind, {
  String secret = '',
  String username = '',
  String baseUrl = '',
}) => StreamingSource(
  name: kind.name,
  kind: kind,
  baseUrl: baseUrl,
  secret: secret,
  username: username,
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

ResponseBody _body(String text, {int status = 200, bool json = false}) =>
    ResponseBody.fromString(
      text,
      status,
      headers: {
        Headers.contentTypeHeader: [
          json ? 'application/json' : 'text/html; charset=utf-8',
        ],
      },
    );

Dio _dio(_Fake fake) => Dio()..httpClientAdapter = fake;

const String _hhHome = '''
<a href="/watch/alpha-series/"><img src="https://img.hentaihaven.xxx/a.jpg" alt="Alpha Series"></a>
<a href="/watch/beta-series/"><img src="https://img.hentaihaven.xxx/b.jpg" alt="Beta Series"></a>
<a href="/series/futanari/">Futanari</a>
''';

void main() {
  group('§743 Hentai Haven', () {
    test('403 with session retries guest, never blames sign-in', () async {
      final _Fake fake = _Fake(
        (options) => options.headers.containsKey('Cookie')
            ? _body('blocked', status: 403)
            : _body(_hhHome),
      );
      final List<StreamingEntry> entries = await browseStreamingDefinedSection(
        _src(StreamingSourceKind.hentaiHaven, secret: 'session=abc'),
        StreamingBrowseMode.newStreams,
        dio: _dio(fake),
      );
      expect(entries.map((e) => e.title), contains('Alpha Series'));
      expect(fake.requests.length, 2);
      expect(fake.requests.first.headers['User-Agent'], contains('Chrome/131'));
    });

    test('403 guest too: honest bot-check error', () async {
      final _Fake fake = _Fake((_) => _body('blocked', status: 403));
      await expectLater(
        browseStreamingDefinedSection(
          _src(StreamingSourceKind.hentaiHaven, secret: 'session=abc'),
          StreamingBrowseMode.newStreams,
          dio: _dio(fake),
        ),
        throwsA(
          predicate(
            (Object e) =>
                '$e'.contains('bot check') && '$e'.contains('not blamed'),
          ),
        ),
      );
    });

    test('Categories is the full genre list, hard block on', () async {
      final _Fake fake = _Fake(
        (_) => _body(
          jsonEncode({
            'genres': [
              {'name': 'Futanari', 'slug': 'futanari', 'count': 10},
              {'name': 'Uncensored', 'slug': 'uncensored', 'count': 9},
              {'name': 'Teen Hentai', 'slug': 'teen-hentai', 'count': 8},
              {'name': 'Schoolgirl', 'slug': 'schoolgirl', 'count': 7},
              {'name': 'Yuri', 'slug': 'yuri', 'count': 6},
            ],
          }),
          json: true,
        ),
      );
      final List<StreamingEntry> entries = await browseStreamingDefinedSection(
        _src(StreamingSourceKind.hentaiHaven),
        StreamingBrowseMode.categories,
        dio: _dio(fake),
      );
      expect(entries.length, 3);
      expect(entries.every((e) => e.isFolder), isTrue);
      expect(
        entries.map((e) => e.url),
        contains('https://hentaihaven.xxx/series/futanari/'),
      );
      expect(entries.map((e) => e.title), isNot(contains('Teen Hentai')));
    });

    test('R34 opened category parses RSC-only videos', () {
      const String html =
          r'<a href="/rule34/categories/">Categories</a>'
          r'{\"slug\":\"wolf-video\",\"status\":\"publish\",'
          r'\"type\":\"rule34-video\",\"link\":\"https://cms.hentaihaven.xxx/rule34/video/wolf-video/\",'
          r'\"title\":{\"rendered\":\"Wolf Video\"},\"meta\":{},'
          r'\"thumbnail_url\":\"https://img.hentaihaven.xxx/w.jpg\"}';
      final List<StreamingEntry> entries = parseHentaiHavenCards(
        html,
        _src(StreamingSourceKind.hentaiHaven),
        'https://hentaihaven.xxx/rule34/category/zootopia/',
      );
      expect(entries.length, 1);
      expect(entries.single.title, 'Wolf Video');
      expect(
        entries.single.url,
        'https://hentaihaven.xxx/rule34/video/wolf-video/',
      );
      expect(entries.single.thumbnailUrl, contains('w.jpg'));
    });

    test('R34 term listing uses the HAR API folders', () async {
      final _Fake fake = _Fake(
        (_) => _body(
          jsonEncode({
            'data': [
              {'name': 'Zootopia', 'slug': 'zootopia', 'count': 42},
              {'name': 'Teen', 'slug': 'teen', 'count': 1},
            ],
            'total': 2,
          }),
          json: true,
        ),
      );
      final List<StreamingEntry> entries = await browseStreamingSource(
        _src(
          StreamingSourceKind.hentaiHaven,
          baseUrl: 'https://hentaihaven.xxx/rule34/categories/',
        ),
        path: 'https://hentaihaven.xxx/rule34/categories/',
        dio: _dio(fake),
      );
      expect(entries.length, 1);
      expect(entries.single.isFolder, isTrue);
      expect(entries.single.category, '42 videos');
      expect(fake.requests.single.uri.path, '/api/rule34/');
    });
  });

  group('§744 Hanime Home/Categories uncrossed', () {
    final String catalogue = jsonEncode({
      'data': [
        {
          'id': 1,
          'name': 'Old Wolf',
          'slug': 'old-wolf-1',
          'cover_url': 'https://hanime-cdn.com/1.jpg',
          'brand': 'Studio',
          'tags': ['furry', 'anal'],
          'views': 999,
          'created_at_unix': 100,
        },
        {
          'id': 2,
          'name': 'New Wolf',
          'slug': 'new-wolf-1',
          'cover_url': 'https://hanime-cdn.com/2.jpg',
          'brand': 'Studio',
          'tags': ['furry'],
          'views': 10,
          'created_at_unix': 200,
        },
        {
          'id': 3,
          'name': 'Blocked One',
          'slug': 'blocked-1',
          'cover_url': '',
          'brand': 'Studio',
          'tags': ['teen'],
          'views': 5000,
          'created_at_unix': 300,
        },
      ],
    });

    test('Home is newest cards, Categories is tag folders', () async {
      final _Fake fake = _Fake((_) => _body(catalogue, json: true));
      final Dio dio = _dio(fake);
      final List<StreamingEntry> home = await browseStreamingDefinedSection(
        _src(StreamingSourceKind.hanime),
        StreamingBrowseMode.newStreams,
        dio: dio,
      );
      expect(home.first.title, 'New Wolf');
      expect(home.every((e) => !e.isFolder), isTrue);
      expect(home.map((e) => e.title), isNot(contains('Blocked One')));

      final List<StreamingEntry> categories =
          await browseStreamingDefinedSection(
            _src(StreamingSourceKind.hanime),
            StreamingBrowseMode.categories,
            dio: dio,
          );
      expect(categories.every((e) => e.isFolder), isTrue);
      expect(categories.first.title, 'Furry');
      expect(categories.first.category, '2 videos');
      expect(categories.map((e) => e.title), isNot(contains('Teen')));
    });

    test('Hot sorts by views, search and tag filter', () async {
      final _Fake fake = _Fake((_) => _body(catalogue, json: true));
      final Dio dio = _dio(fake);
      final List<StreamingEntry> hot = await browseStreamingDefinedSection(
        _src(StreamingSourceKind.hanime),
        StreamingBrowseMode.popular,
        dio: dio,
      );
      expect(hot.first.title, 'Old Wolf');
      final List<StreamingEntry> random = await browseStreamingDefinedSection(
        _src(StreamingSourceKind.hanime),
        StreamingBrowseMode.random,
        dio: dio,
      );
      expect(random.length, 1);
      expect(random.single.isFolder, isFalse);
      final List<StreamingEntry> found = await searchStreamingSource(
        _src(StreamingSourceKind.hanime),
        'tag:anal',
        dio: dio,
      );
      expect(found.map((e) => e.title), ['Old Wolf']);
    });
  });

  group('§744 HentaiLa Categories audit', () {
    test('Categories lists genres, folder opens its filter', () async {
      final _Fake fake = _Fake((options) {
        if (options.uri.path == '/hub') {
          return _body(
            '<a href="/catalogo?genre=futanari">F</a>'
            '<a href="/catalogo?genre=escolares">E</a>'
            '<a href="/catalogo?genre=yuri">Y</a>',
          );
        }
        return _body(
          jsonEncode({
            'nodes': [
              {
                'data': [
                  {'slug': 'wolf-series', 'title': 'Wolf Series', 'id': 5},
                ],
              },
            ],
          }),
          json: true,
        );
      });
      final Dio dio = _dio(fake);
      final List<StreamingEntry> categories =
          await browseStreamingDefinedSection(
            _src(StreamingSourceKind.hentaila),
            StreamingBrowseMode.categories,
            dio: dio,
          );
      expect(categories.map((e) => e.title), ['Futanari', 'Yuri']);
      expect(categories.every((e) => e.isFolder), isTrue);

      final List<StreamingEntry> opened = await browseStreamingSource(
        _src(StreamingSourceKind.hentaila),
        path: 'https://hentaila.com/catalogo?genre=yuri',
        dio: dio,
      );
      expect(opened.single.title, 'Wolf Series');
      expect(fake.requests.last.uri.queryParameters['genre'], 'yuri');
    });
  });

  group('§745 HentaiLa Google sign-in', () {
    test('auth round-trip hosts allowed, ads refused', () {
      bool allowed(String url) =>
          captureHostNavigationAllowed('https://hentaila.com', Uri.parse(url));
      expect(allowed('https://accounts.google.com/o/oauth2/v2/auth'), isTrue);
      expect(allowed('https://xyz.supabase.co/auth/v1/callback'), isTrue);
      expect(allowed('https://hentaila.com/cuenta/listas'), isTrue);
      expect(allowed('https://ads.example.com/pop'), isFalse);
    });

    test('return from Google with session cookie lights check', () {
      expect(
        customHostCaptureSessionReady(
          cookies: const {'session': 'abc'},
          pageHtml: '<html>Procesando...</html>',
          pageUrl: 'https://hentaila.com/',
          host: 'hentaila.com',
          returnedFromExternalAuth: true,
        ),
        isTrue,
      );
      // Guest never made the round-trip: stays opaque.
      expect(
        customHostCaptureSessionReady(
          cookies: const {'session': 'abc'},
          pageHtml: '<html>Procesando...</html>',
          pageUrl: 'https://hentaila.com/',
          host: 'hentaila.com',
        ),
        isFalse,
      );
    });
  });
}
