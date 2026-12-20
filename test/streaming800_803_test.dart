import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);
  final (int, Object?) Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final (int status, Object? body) = handler(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('§800 no local like', () {
    StreamingSource source(StreamingSourceKind kind, {String secret = ''}) =>
        StreamingSource(
          name: kind.name,
          kind: kind,
          baseUrl: 'https://example.com',
          secret: secret,
        );

    test('only Hentai Haven signed in syncs a like', () {
      expect(
        streamingLikeSyncsWithAccount(
          source(StreamingSourceKind.hentaiHaven, secret: 'cookie=x'),
        ),
        isTrue,
      );
      // Anikoto signed in: Status syncs, like does not —
      // bookmarks are the save, never a local heart.
      expect(
        streamingLikeSyncsWithAccount(
          source(StreamingSourceKind.anikoto, secret: 'cookie=x'),
        ),
        isFalse,
      );
      expect(
        streamingLikeSyncsWithAccount(source(StreamingSourceKind.hentaiHaven)),
        isFalse,
      );
      expect(
        streamingLikeSyncsWithAccount(
          source(StreamingSourceKind.youtube, secret: 'token'),
        ),
        isFalse,
      );
      expect(
        streamingLikeSyncsWithAccount(
          source(StreamingSourceKind.picarto, secret: 'token'),
        ),
        isFalse,
      );
    });
  });

  group('§801 Picarto categories filter', () {
    const source = StreamingSource(
      name: 'Picarto',
      kind: StreamingSourceKind.picarto,
      baseUrl: 'https://picarto.tv/explore/stream',
    );

    test('opening Podcasts lists only Podcasts lives', () async {
      final adapter = _FakeAdapter(
        (_) => (
          200,
          [
            {'name': 'uno', 'category': 'Podcasts', 'title': 'Charla'},
            {'name': 'dos', 'category': 'Talks', 'title': 'Otra'},
            {'name': 'tres', 'category': 'podcasts', 'title': 'Más'},
          ],
        ),
      );
      final dio = Dio()..httpClientAdapter = adapter;
      final entries = await browseStreamingDefinedSection(
        source,
        StreamingBrowseMode.categories,
        dio: dio,
        urlOverride:
            'https://picarto.tv/explore/categories?category_name=Podcasts',
      );
      expect(entries.map((e) => e.author), ['uno', 'tres']);
    });
  });

  group('§802 Picarto clips', () {
    const source = StreamingSource(
      name: 'Picarto',
      kind: StreamingSourceKind.picarto,
      baseUrl: 'https://picarto.tv/explore/stream',
    );

    test('clip rows parse the bare channel-videos list', () {
      final clips = picartoClipEntries(
        [
          {'title': 'Grabación', 'file': 'https://x/v.mp4', 'adult': false},
          {'title': 'Con id', 'id': 42},
        ],
        source,
        'canal',
      );
      expect(clips, hasLength(2));
      expect(clips.first.url, 'https://x/v.mp4');
      expect(clips.last.url, 'https://picarto.tv/canal/videos/42');
    });

    test('clips fetch channel videos, not channel info', () async {
      final adapter = _FakeAdapter((options) {
        final String url = options.uri.toString();
        if (url.endsWith('/online') || url.contains('/online?')) {
          return (
            200,
            [
              {'name': 'canal', 'category': 'Creative'},
            ],
          );
        }
        if (url.contains('/channel/name/canal/videos')) {
          return (
            200,
            [
              {'title': 'Clip real', 'file': 'https://x/c.mp4'},
            ],
          );
        }
        return (404, {'error': 'nope'});
      });
      final dio = Dio()..httpClientAdapter = adapter;
      final clips = await fetchPicartoClips(source, dio: dio);
      expect(clips.single.title, 'Clip real');
      expect(
        adapter.requests.map((r) => r.uri.toString()),
        contains(contains('/channel/name/canal/videos')),
      );
    });
  });

  group('§803 Kick public routes survive a 403 cookie', () {
    const source = StreamingSource(
      name: 'Kick',
      kind: StreamingSourceKind.kick,
      baseUrl: 'https://kick.com/browse',
      secret: 'session=x',
    );

    test('403 with session retries guest without cookie', () async {
      final adapter = _FakeAdapter((options) {
        final bool hasCookie = options.headers.containsKey('Cookie');
        return hasCookie
            ? (403, {'error': 'bot check'})
            : (
                200,
                {
                  'data': [
                    {'slug': 'canal', 'username': 'canal', 'title': 'Vivo'},
                  ],
                },
              );
      });
      final dio = Dio()..httpClientAdapter = adapter;
      final response = await kickPublicGet(
        source,
        'https://web.kick.com/api/v1/livestreams',
        referer: 'https://kick.com/',
        dio: dio,
      );
      expect(response.statusCode, 200);
      expect(adapter.requests, hasLength(2));
      expect(adapter.requests.last.headers.containsKey('Cookie'), isFalse);
      expect(
        parseKickLivestreams(response.data, source).single.author,
        'canal',
      );
    });

    test('guest source never retries', () async {
      final adapter = _FakeAdapter((_) => (403, {'error': 'nope'}));
      final dio = Dio()..httpClientAdapter = adapter;
      final response = await kickPublicGet(
        source.copyWith(secret: ''),
        'https://web.kick.com/api/v1/livestreams',
        referer: 'https://kick.com/',
        dio: dio,
      );
      expect(response.statusCode, 403);
      expect(adapter.requests, hasLength(1));
    });
  });
}
