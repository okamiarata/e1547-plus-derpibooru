import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §824 (Okami 2026-12-20 15:33 CST): «No hay
/// bookmarks en el menu, y los bookmarks se estan
/// mandando a playlists» (AniPM menu). Bookmarks is
/// the local save on every Streaming source (§800),
/// so every menu carries it once, and a bookmark-only
/// copy never lists under Playlist.
void main() {
  StreamingSource src(StreamingSourceKind kind) => StreamingSource(
    name: kind.name,
    kind: kind,
    baseUrl: switch (kind) {
      StreamingSourceKind.hentaila => 'https://hentaila.com',
      StreamingSourceKind.hanime => 'https://hanime.tv',
      StreamingSourceKind.hentaiHaven => 'https://hentaihaven.xxx',
      StreamingSourceKind.anikoto => 'https://anikoto.cz',
      StreamingSourceKind.animeonsen => 'https://www.animeonsen.xyz',
      StreamingSourceKind.anipm => 'https://anipm.pk',
      StreamingSourceKind.youtube => 'https://www.youtube.com',
      StreamingSourceKind.tiktok => 'https://www.tiktok.com',
      StreamingSourceKind.bilibili => 'https://www.bilibili.com',
      StreamingSourceKind.picarto => 'https://picarto.tv',
      StreamingSourceKind.twitch => 'https://www.twitch.tv',
      StreamingSourceKind.kick => 'https://kick.com',
      _ => '',
    },
    nsfw: true,
  );

  test('§824 every defined Streaming menu has Bookmarks once', () {
    for (final kind in const [
      StreamingSourceKind.hentaila,
      StreamingSourceKind.hanime,
      StreamingSourceKind.hentaiHaven,
      StreamingSourceKind.anikoto,
      StreamingSourceKind.animeonsen,
      StreamingSourceKind.anipm,
      StreamingSourceKind.youtube,
      StreamingSourceKind.tiktok,
      StreamingSourceKind.bilibili,
      StreamingSourceKind.picarto,
      StreamingSourceKind.twitch,
      StreamingSourceKind.kick,
    ]) {
      final labels = [
        for (final item in streamingMenuFor(src(kind))) item.label,
      ];
      expect(
        labels.where((label) => label == 'Bookmarks'),
        hasLength(1),
        reason: '$kind: $labels',
      );
    }
  });

  test('§824 bookmark-only copies stay out of Playlist', () {
    expect(streamingItemIsBookmarkOnly(const ['bookmark']), isTrue);
    expect(
      streamingItemIsBookmarkOnly(const ['bookmark', 'playlist:Wolves']),
      isFalse,
    );
    expect(streamingItemIsBookmarkOnly(const ['playlist:Wolves']), isFalse);
    expect(streamingItemIsBookmarkOnly(const []), isFalse);
  });
}
