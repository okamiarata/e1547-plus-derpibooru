import 'dart:convert';

import 'package:dio/dio.dart';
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

Dio _dio(_Fake fake) => Dio()..httpClientAdapter = fake;

ResponseBody _json(Object body, [int status = 200]) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

StreamingSource _picarto({String secret = ''}) => StreamingSource(
  name: 'Picarto',
  kind: StreamingSourceKind.picarto,
  baseUrl: 'https://picarto.tv/explore/stream',
  secret: secret,
  authKind: secret.contains('=') ? 'web' : 'none',
);

Map<String, Object?> _exploreRow(
  String name, {
  bool adult = false,
  bool gaming = false,
  String category = 'Furry',
}) => {
  'id': 42,
  'name': name,
  'title': 'Dibujando en vivo',
  'adult': adult,
  'online': true,
  'gaming': gaming,
  'viewers': 7,
  'avatar': 'https://images.picarto.tv/avatar.jpg',
  'image_thumbnail': 'https://thumb-us.picarto.tv/thumbnail/$name.jpg',
  'categories': [
    {'id': 8, 'name': category},
  ],
  'tags': [
    {'id': 59, 'name': 'furry'},
  ],
};

void main() {
  group('§865 Picarto Following / Manage follows (HAR)', () {
    test('Following uses explore filter_params[following]', () async {
      final fake = _Fake((options) {
        expect(options.uri.host, 'ptvintern.picarto.tv');
        expect(options.uri.path, '/api/explore');
        expect(options.uri.queryParameters['type'], 'stream');
        expect(options.uri.queryParameters['filter_params[following]'], 'true');
        expect(options.uri.queryParameters['filter_params[adult]'], 'true');
        expect(options.headers['Cookie'], 'session=abc');
        return _json({
          'data': [_exploreRow('seguida')],
          'total': 1,
        });
      });
      final entries = await browseStreamingDefinedSection(
        _picarto(secret: 'session=abc'),
        StreamingBrowseMode.follows,
        dio: _dio(fake),
        nsfwAllowed: true,
      );
      expect(entries.single.author, 'seguida');
      expect(entries.single.isLive, isTrue);
      expect(entries.single.category, 'Furry');
    });

    test('Manage follows lists /api/following/<id>, live first', () async {
      final fake = _Fake((options) {
        if (options.uri.path == '/ptvapi') {
          return _json({
            'data': {
              'me': {
                'id': 123,
                'channel': {'name': 'yo'},
              },
            },
          });
        }
        expect(options.uri.path, '/api/following/123');
        return _json({
          'following': [
            {
              'id': 1,
              'channel_name': 'offline',
              'name': 'offline',
              'online': false,
              'avatar': 'https://images.picarto.tv/a.jpg',
              'image_thumbnail': 'https://thumb.picarto.tv/t.jpg',
              'categories': [
                {'id': 8, 'name': 'Furry'},
              ],
            },
            {
              'id': 2,
              'channel_name': 'envivo',
              'name': 'envivo',
              'online': true,
              'categories': [
                {'id': 1, 'name': 'Creative'},
              ],
            },
          ],
        });
      });
      final entries = await browseStreamingDefinedSection(
        _picarto(secret: 'session=abc'),
        StreamingBrowseMode.follows,
        dio: _dio(fake),
        variant: 'manageFollows',
      );
      expect(entries.map((e) => e.author), ['envivo', 'offline']);
      expect(entries.first.isLive, isTrue);
      expect(entries.last.isLive, isFalse);
    });

    test('guest Following asks sign-in, never fakes', () async {
      expect(
        () => browseStreamingDefinedSection(
          _picarto(),
          StreamingBrowseMode.follows,
          dio: _dio(_Fake((_) => _json({}))),
        ),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('§866 Picarto Home filters / Categories / Clips (HAR)', () {
    test('Home filters ride filter_params, adult only NSFW on', () async {
      final fake = _Fake((options) {
        final q = options.uri.queryParameters;
        expect(q['filter_params[gaming]'], 'true');
        expect(q['filter_params[multistream]'], 'true');
        expect(q.containsKey('filter_params[adult]'), isFalse);
        expect(q['order_by[field]'], 'viewers');
        return _json({
          'data': [
            _exploreRow('gamer', gaming: true),
            _exploreRow('adulta', adult: true, gaming: true),
          ],
        });
      });
      final entries = await browseStreamingDefinedSection(
        _picarto(),
        StreamingBrowseMode.newStreams,
        dio: _dio(fake),
        variant: 'gaming,multistream',
      );
      // Adult row hidden while NSFW is off.
      expect(entries.map((e) => e.author), ['gamer']);
    });

    test('Categories folders from languages-categories with ids', () async {
      final fake = _Fake(
        (_) => _json({
          'categories': [
            {'id': 1, 'label': 'Creative', 'online_channels': 16},
            {'id': 8, 'label': 'Furry', 'online_channels': 46},
            {'id': 22, 'label': 'Adult', 'online_channels': 18},
          ],
        }),
      );
      final folders = await browseStreamingDefinedSection(
        _picarto(),
        StreamingBrowseMode.categories,
        dio: _dio(fake),
      );
      expect(folders.map((e) => e.title), ['Furry', 'Creative']);
      expect(folders.first.category, '46 live');
      expect(folders.first.url, contains('category_id=8'));
    });

    test('opened category filters explore by category', () async {
      final fake = _Fake((options) {
        expect(options.uri.queryParameters['filter_params[category]'], '8');
        return _json({
          'data': [
            _exploreRow('furra'),
            _exploreRow('otra', category: 'Creative'),
          ],
        });
      });
      final entries = await browseStreamingDefinedSection(
        _picarto(),
        StreamingBrowseMode.categories,
        dio: _dio(fake),
        urlOverride:
            'https://picarto.tv/explore/categories/8/Furry'
            '?category_name=Furry&category_id=8',
      );
      expect(entries.map((e) => e.author), ['furra']);
    });

    test('Clips are explore type=video recordings, paginated', () async {
      final fake = _Fake((options) {
        expect(options.uri.queryParameters['type'], 'video');
        expect(options.uri.queryParameters['page'], '2');
        return _json({
          'data': [
            {
              'id': 99,
              'title': 'Grabación',
              'adult': false,
              'video_recording_image_url': 'https://rec.picarto.tv/t.jpg',
              'channel': {'name': 'canal', 'avatar': 'https://x/a.jpg'},
              'category': {'id': 8, 'name': 'Furry'},
            },
            {
              'id': 100,
              'title': 'Adulta',
              'adult': true,
              'channel': {'name': 'canal'},
              'category': {'id': 22, 'name': 'Adult'},
            },
          ],
        });
      });
      final clips = await browseStreamingDefinedSection(
        _picarto(),
        StreamingBrowseMode.clips,
        dio: _dio(fake),
        page: 2,
      );
      expect(clips.single.title, 'Grabación');
      expect(clips.single.url, 'https://picarto.tv/canal/videos/99');
      expect(clips.single.isLive, isFalse);
    });
  });

  group('§867 Picarto Recommended (HAR)', () {
    test('menu carries Recommended and route answers', () async {
      expect(
        streamingMenuFor(_picarto()).map((i) => i.mode),
        contains(StreamingBrowseMode.recommended),
      );
      final fake = _Fake((options) {
        if (options.uri.path == '/ptvapi') {
          return _json({
            'data': {
              'me': {'id': 123},
            },
          });
        }
        expect(options.uri.path, '/api/recommended-channels/123');
        expect(options.uri.queryParameters['first'], '10');
        return _json({
          'recommendedChannels': [_exploreRow('recomendada')],
        });
      });
      final entries = await browseStreamingDefinedSection(
        _picarto(secret: 'session=abc'),
        StreamingBrowseMode.recommended,
        dio: _dio(fake),
      );
      expect(entries.single.author, 'recomendada');
    });
  });
}
