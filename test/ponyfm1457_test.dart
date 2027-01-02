import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

// §1457 (Okami 2027-01-02 10:13 CST): only songs
// appeared; Songs/Albums/Playlists/Artists/Favoritos
// buttons belong above the Pony.fm listing, each
// loading its HAR section directly.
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

ResponseBody _body(String body, int status, String type) =>
    ResponseBody.fromString(
      body,
      status,
      headers: {
        Headers.contentTypeHeader: [type],
      },
    );

String _html() =>
    '<script data-page="app" type="application/json">'
    '${jsonEncode({'component': 'home/index', 'props': <String, Object?>{}, 'version': 'v1'})}'
    '</script>';

Map<String, Object?> _collection(String title, String url) => {
  'id': 7,
  'title': title,
  'url': url,
  'user': {'name': 'Artist', 'url': 'https://pony.fm/artist'},
  'covers': {'normal': 'https://pony.fm/c/normal.jpg'},
};

void main() {
  const guest = StreamingSource(
    name: 'Pony.fm',
    kind: StreamingSourceKind.ponyFm,
    baseUrl: 'https://pony.fm',
  );
  setUp(ponyFmResetInertiaVersionForTest);

  test('top tabs are Songs Albums Playlists Artists Favoritos', () {
    expect(ponyFmTopTabs.map((t) => t.$1), [
      'Songs',
      'Albums',
      'Playlists',
      'Artists',
      'Favoritos',
    ]);
  });

  test('Albums/Playlists/Artists tabs load their HAR folders', () async {
    final fake = _Fake((o) {
      if (o.uri.path == '/') return _body(_html(), 200, 'text/html');
      final props = switch (o.uri.path) {
        '/albums' => {
          'albums': [_collection('Album A', 'https://pony.fm/albums/7')],
        },
        '/playlists' => {
          'playlists': [_collection('List A', 'https://pony.fm/playlists/7')],
        },
        '/artists' => {
          'artists': [
            {
              'name': 'Artist A',
              'slug': 'artist-a',
              'avatars': {'normal': 'https://pony.fm/a/normal.jpg'},
            },
          ],
        },
        _ => <String, Object?>{},
      };
      return _body(
        jsonEncode({'props': props, 'version': 'v1'}),
        200,
        'application/json',
      );
    });
    final dio = Dio()..httpClientAdapter = fake;
    final albums = await browsePonyFmTab(guest, 'albums', dio: dio);
    final playlists = await browsePonyFmTab(guest, 'playlists', dio: dio);
    final artists = await browsePonyFmTab(guest, 'artists', dio: dio);
    expect(albums.single.title, 'Album A');
    expect(albums.single.isFolder, isTrue);
    expect(playlists.single.title, 'List A');
    expect(playlists.single.isFolder, isTrue);
    expect(artists.single.title, 'Artist A');
    expect(artists.single.isFolder, isTrue);
    expect(
      fake.requests.map((r) => r.uri.path),
      containsAllInOrder(['/albums', '/playlists', '/artists']),
    );
  });

  test('Favoritos guest asks sign-in, never local list', () async {
    await expectLater(
      browsePonyFmTab(guest, 'favourites'),
      throwsA(isA<StateError>()),
    );
  });
}
