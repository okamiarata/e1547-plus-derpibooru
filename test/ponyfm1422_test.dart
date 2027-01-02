import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/studio/data/playlist.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

// §1422: Pony.fm HARs (Okami 2027-01-01 18:09 CST,
// login included) — Inertia props catalogue,
// /api/web/search, stream playback, favourite
// toggle confirmed by is_favourited.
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
    if (requestStream != null) await requestStream.drain<void>();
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

Map<String, Object?> _track(int id, String title) => {
  'id': id,
  'title': title,
  'user': {'id': 7, 'name': 'Artist', 'url': 'https://pony.fm/artist'},
  'url': 'https://pony.fm/tracks/$id-x',
  'is_explicit': false,
  'genre': {'id': 1, 'slug': 'electronic', 'name': 'Electronic'},
  'covers': {'normal': 'https://pony.fm/i$id/normal.jpg'},
  'streams': {
    'mp3': 'https://pony.fm/t$id/stream.mp3',
    'opus': 'https://pony.fm/t$id/stream.opus',
  },
  'user_data': {'is_favourited': false},
};

void main() {
  setUp(ponyFmResetInertiaVersionForTest);
  const guest = StreamingSource(
    name: 'Pony.fm',
    kind: StreamingSourceKind.ponyFm,
    baseUrl: 'https://pony.fm',
  );
  const signed = StreamingSource(
    name: 'Pony.fm',
    kind: StreamingSourceKind.ponyFm,
    baseUrl: 'https://pony.fm',
    username: 'somepony',
    secret: 'ponyfm_session=abc; XSRF-TOKEN=tok%3D',
    authKind: 'web',
  );

  test('home/hot read Inertia props, audio stream entries', () async {
    final fake = _Fake(
      (o) => _json({
        'props': {
          'tracks': [_track(1, 'One'), _track(2, 'Two')],
        },
      }),
    );
    final dio = Dio()..httpClientAdapter = fake;
    final home = await browseStreamingDefinedSection(
      guest,
      StreamingBrowseMode.newStreams,
      dio: dio,
      page: 2,
    );
    expect(home, hasLength(2));
    expect(home.first.mediaKind, PlaylistMediaKind.audio);
    expect(home.first.url, 'https://pony.fm/t1/stream.mp3');
    expect(home.first.originId, 'track:1');
    expect(home.first.author, 'Artist');
    expect(fake.requests.last.uri.path, '/tracks');
    expect(fake.requests.last.uri.queryParameters['page'], '2');
    expect(fake.requests.last.headers['X-Inertia'], 'true');
    expect(fake.requests.last.headers.containsKey('Cookie'), isFalse);

    final hot = await browseStreamingDefinedSection(
      guest,
      StreamingBrowseMode.popular,
      dio: dio,
      page: 2,
    );
    expect(hot, hasLength(2));
    expect(fake.requests.last.uri.queryParameters['filter'], 'sort-trending');
  });

  test('search mixes tracks/albums/playlists/artists', () async {
    final fake = _Fake(
      (o) => _json({
        'results': {
          'tracks': [_track(3, 'Found')],
          'albums': [
            {
              'id': 9,
              'title': 'Album',
              'url': 'https://pony.fm/albums/9-album',
              'covers': {'normal': 'https://pony.fm/i9/normal.jpg'},
              'user': {'name': 'Artist'},
            },
          ],
          'playlists': const [],
          'users': [
            {
              'id': 7,
              'name': 'Artist',
              'slug': 'artist',
              'avatars': {'normal': 'https://pony.fm/a.jpg'},
            },
          ],
        },
      }),
    );
    final dio = Dio()..httpClientAdapter = fake;
    final found = await searchStreamingSource(guest, 'found', dio: dio);
    expect(found, hasLength(3));
    expect(found[1].isFolder, isTrue);
    expect(found[1].originId, 'album:9');
    expect(found[2].url, 'https://pony.fm/artist/content');
    expect(fake.requests.single.uri.path, '/api/web/search');
  });

  test('favourite toggle rides session+XSRF, confirmed', () async {
    final fake = _Fake((o) => _json({'is_favourited': true}));
    final dio = Dio()..httpClientAdapter = fake;
    final entry = ponyFmTrackEntry(_track(5, 'Fav'), signed)!;
    await ponyFmSetFavourite(signed, entry, favourite: true, dio: dio);
    final req = fake.requests.single;
    expect(req.uri.path, '/api/web/favourites/toggle');
    expect(req.headers['x-xsrf-token'], 'tok=');
    expect(req.headers['Cookie'], contains('ponyfm_session='));
    expect(streamingLikeSyncsWithAccount(signed), isTrue);
    expect(streamingLikeSyncsWithAccount(guest), isFalse);
    await expectLater(
      ponyFmSetFavourite(guest, entry, favourite: true, dio: dio),
      throwsStateError,
    );
  });

  test('categories folders and favourites need session', () async {
    final cats = await browseStreamingDefinedSection(
      guest,
      StreamingBrowseMode.categories,
    );
    expect(cats.map((e) => e.title), ['Albums', 'Playlists', 'Artists']);
    await expectLater(
      browseStreamingDefinedSection(guest, StreamingBrowseMode.favourites),
      throwsStateError,
    );
  });
}
