import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

// §1456 (Okami 2027-01-02 10:11 CST): «Las canciones
// de pony fm no traen like» — playing a track showed
// only Bookmarks, no heart, because the heart gate
// was signed-in only and the entry never carried the
// account favourite state the HAR props report
// (user_data.is_favourited). Songs/albums/playlists
// now always carry the heart; guest tapping signs in
// first, then the HAR toggle writes — never local.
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

void main() {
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
  Map<String, Object?> track(bool fav) => {
    'id': 5,
    'title': 'Song',
    'user': {'name': 'Artist', 'url': 'https://pony.fm/artist'},
    'covers': {'normal': 'https://pony.fm/i5/normal.jpg'},
    'streams': {'mp3': 'https://pony.fm/t5/stream.mp3'},
    'user_data': {'is_favourited': fav},
  };

  test('guest song carries heart and reported state', () {
    final entry = ponyFmTrackEntry(track(true), guest)!;
    expect(entry.liked, isTrue);
    expect(streamingHeartVisible(guest, entry), isTrue);
    expect(streamingLikeSyncsWithAccount(guest), isFalse);
    final plain = ponyFmTrackEntry(track(false), signed)!;
    expect(plain.liked, isFalse);
    expect(streamingHeartVisible(signed, plain), isTrue);
  });

  test('album/playlist heart, artist folder none', () {
    final album = ponyFmCollectionFolder(
      {
        'id': 9,
        'title': 'Album',
        'url': 'https://pony.fm/albums/9-album',
        'user_data': {'is_favourited': true},
      },
      guest,
      type: 'album',
    )!;
    expect(album.liked, isTrue);
    expect(streamingHeartVisible(guest, album), isTrue);
    final artist = ponyFmArtistFolder({
      'id': 7,
      'name': 'Artist',
      'slug': 'artist',
    })!;
    expect(streamingHeartVisible(guest, artist), isFalse);
    expect(streamingHeartVisible(guest), isFalse);
  });

  test('toggle still writes HAR shape, guest refused', () async {
    final fake = _Fake(
      (o) => ResponseBody.fromString(
        jsonEncode({'is_favourited': true}),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      ),
    );
    final dio = Dio()..httpClientAdapter = fake;
    final entry = ponyFmTrackEntry(track(false), signed)!;
    await ponyFmSetFavourite(signed, entry, favourite: true, dio: dio);
    expect(fake.requests.single.uri.path, '/api/web/favourites/toggle');
    await expectLater(
      ponyFmSetFavourite(guest, entry, favourite: true, dio: dio),
      throwsStateError,
    );
  });
}
