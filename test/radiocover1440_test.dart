import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

// §1440: Okami Android 2027-01-02 01:50 CST Mew Wave —
// song cover in the bottom bar only, blurred source icon
// on top. Detail/fullscreen resolve the live session
// cover, not the snapshot post preview.
void main() {
  const station = PlaylistItem(
    id: 1440,
    title: 'Mew Wave Radio',
    mediaKind: PlaylistMediaKind.audio,
    sourceKind: PlaylistSourceKind.radio,
    artist: 'Mew Wave Radio',
    sourceHost: 'radio.furry-feline.com',
    url: 'https://radio.furry-feline.com/listen/mewwaveradio/radio.opus',
  );

  test('live song cover wins over snapshot preview', () {
    final playback = PlaylistPlayback();
    // Detail opened before the song art landed: preview is
    // the source icon the session seeded first.
    final post = playlistItemPost(
      station.copyWith(
        thumbnailUrl: 'https://radio.furry-feline.com/favicon.ico',
      ),
    );
    playback.item = station.copyWith(
      thumbnailUrl: 'https://radio.furry-feline.com/art/song.jpg',
    );
    expect(
      liveRadioCoverUrl(playback, post),
      'https://radio.furry-feline.com/art/song.jpg',
    );
  });

  test('no art falls back to source icon, manual cover wins', () {
    final playback = PlaylistPlayback();
    final post = playlistItemPost(station);
    playback.item = station;
    expect(
      liveRadioCoverUrl(playback, post),
      'https://radio.furry-feline.com/favicon.ico',
    );
    playback.item = station.copyWith(
      thumbnailUrl: 'https://radio.furry-feline.com/art/song.jpg',
      coverPath: '/covers/manual.jpg',
    );
    expect(liveRadioCoverUrl(playback, post), '/covers/manual.jpg');
  });

  test('other post and non-radio keep their own cover', () {
    final playback = PlaylistPlayback();
    playback.item = station.copyWith(
      thumbnailUrl: 'https://radio.furry-feline.com/art/song.jpg',
    );
    final other = playlistItemPost(
      const PlaylistItem(
        id: 1441,
        title: 'Other',
        mediaKind: PlaylistMediaKind.audio,
        sourceKind: PlaylistSourceKind.radio,
        url: 'https://example.com/other.mp3',
      ),
    );
    expect(liveRadioCoverUrl(playback, other), isNull);
    playback.item = const PlaylistItem(
      id: 1440,
      title: 'Mew Wave Radio',
      mediaKind: PlaylistMediaKind.audio,
      sourceKind: PlaylistSourceKind.file,
      url: 'https://radio.furry-feline.com/listen/mewwaveradio/radio.opus',
      thumbnailUrl: 'https://radio.furry-feline.com/art/song.jpg',
    );
    expect(
      liveRadioCoverUrl(playback, playlistItemPost(station)),
      isNull,
    );
  });
}
