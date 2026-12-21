import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

StreamingSource _src({String secret = ''}) => StreamingSource(
  name: 'AnimeOnsen',
  kind: StreamingSourceKind.animeonsen,
  baseUrl: 'https://www.animeonsen.xyz',
  secret: secret,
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

ResponseBody _json(Object data, {int status = 200}) => ResponseBody.fromString(
  jsonEncode(data),
  status,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

Dio _dio(_Fake fake) => Dio()..httpClientAdapter = fake;

final Map<String, Object?> _index = {
  'content': [
    {
      'content_id': 'jXbGqb07Ne3OVlHV',
      'content_title_en': 'Beastars',
      'total_episodes': 12,
    },
  ],
};

void main() {
  group('§747 AnimeOnsen', () {
    test('menu has no Hot or sections the source lacks', () {
      expect(streamingMenuFor(_src()).map((item) => item.label), [
        'Home',
        'Categories',
        'Search',
        'Random',
        // §781: local Playlist joins AnimeOnsen.
        'Playlist',
        'Status',
        'Profile',
      ]);
    });

    test('Home sends browser agent, site Origin and saved cookie', () async {
      final _Fake fake = _Fake((_) => _json(_index));
      final List<StreamingEntry> entries = await browseStreamingDefinedSection(
        _src(secret: 'session=abc'),
        StreamingBrowseMode.newStreams,
        dio: _dio(fake),
      );
      expect(entries.single.title, 'Beastars');
      // §868: Home is spotlight + index; both carry
      // the same headers.
      final Map<String, dynamic> headers = fake.requests.first.headers;
      expect(headers['User-Agent'], contains('Chrome/131'));
      expect(headers['Origin'], 'https://www.animeonsen.xyz');
      expect(headers['Referer'], 'https://www.animeonsen.xyz/');
      expect(headers['Cookie'], 'session=abc');
    });

    test('401 with expired session retries guest, public loads', () async {
      final _Fake fake = _Fake(
        (options) => options.headers.containsKey('Cookie')
            ? _json({'error': 'unauthorized'}, status: 401)
            : _json(_index),
      );
      final List<StreamingEntry> entries = await browseStreamingDefinedSection(
        _src(secret: 'session=expired'),
        StreamingBrowseMode.newStreams,
        dio: _dio(fake),
      );
      expect(entries.single.title, 'Beastars');
      // §868: index + spotlight, each retrying guest.
      expect(fake.requests.length, 4);
    });

    test('401 guest too: honest error, sign-in not blamed', () async {
      final _Fake fake = _Fake(
        (_) => _json({'error': 'unauthorized'}, status: 401),
      );
      await expectLater(
        browseStreamingDefinedSection(
          _src(secret: 'session=expired'),
          StreamingBrowseMode.newStreams,
          dio: _dio(fake),
        ),
        throwsA(
          predicate(
            (Object e) =>
                '$e'.contains('even as guest') && '$e'.contains('not blamed'),
          ),
        ),
      );
    });

    test('category folder opens its genre index', () async {
      final _Fake fake = _Fake((_) => _json(_index));
      final List<StreamingEntry> entries = await browseStreamingSource(
        _src(),
        path: 'https://www.animeonsen.xyz/genre/avant-garde',
        dio: _dio(fake),
      );
      expect(entries.single.title, 'Beastars');
      expect(
        fake.requests.single.uri.path,
        '/v4/content/index/genre/avant-garde',
      );
    });

    test('Search and genre: search hit their routes', () async {
      final _Fake fake = _Fake(
        (options) => options.uri.host.startsWith('search.')
            ? _json({
                'hits': [
                  {'content_id': 'abc', 'content_title_en': 'Beastars'},
                ],
              })
            : _json(_index),
      );
      final List<StreamingEntry> found = await searchStreamingSource(
        _src(),
        'Beastars',
        dio: _dio(fake),
      );
      expect(found.single.title, 'Beastars');
      final List<StreamingEntry> genre = await searchStreamingSource(
        _src(),
        'genre:Avant Garde',
        dio: _dio(fake),
      );
      expect(genre.single.title, 'Beastars');
      expect(
        fake.requests.last.uri.path,
        '/v4/content/index/genre/avant-garde',
      );
    });

    test('Random imitated draws one title from Home', () async {
      final _Fake fake = _Fake((_) => _json(_index));
      final List<StreamingEntry> entries = await browseStreamingDefinedSection(
        _src(),
        StreamingBrowseMode.random,
        dio: _dio(fake),
      );
      expect(entries.single.title, 'Beastars');
    });

    test('details resolve episodes to embedded watch URLs', () async {
      final _Fake fake = _Fake(
        (_) => _json({
          'metadata': {
            'content_title_en': 'Beastars',
            'total_episodes': 2,
            'episode': [1, {}, {}],
          },
        }),
      );
      final List<StreamingEntry> episodes = await browseStreamingSource(
        _src(),
        path: 'https://www.animeonsen.xyz/details/jXbGqb07Ne3OVlHV',
        dio: _dio(fake),
      );
      expect(episodes.length, 2);
      expect(
        episodes.first.url,
        'https://www.animeonsen.xyz/watch/jXbGqb07Ne3OVlHV?episode=1',
      );
    });

    test('Status reads watch list from /account', () async {
      final _Fake fake = _Fake(
        (_) => ResponseBody.fromString(
          '<a href="/details/jXbGqb07Ne3OVlHV" title="Beastars"></a>',
          200,
          headers: {
            Headers.contentTypeHeader: ['text/html; charset=utf-8'],
          },
        ),
      );
      final List<StreamingEntry> entries = await browseStreamingDefinedSection(
        _src(secret: 'session=abc'),
        StreamingBrowseMode.status,
        dio: _dio(fake),
      );
      expect(entries.single.title, 'Beastars');
      expect(fake.requests.single.uri.path, '/account');
      expect(fake.requests.single.headers['Cookie'], 'session=abc');
    });
  });
}
