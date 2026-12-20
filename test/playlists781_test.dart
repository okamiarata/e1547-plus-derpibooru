import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §781 (Okami 2026-12-20 01:01 CST): «Y las playlist
/// tambien deben poderse crear nuevas o sincronizarse
/// con las de la cuenta». Every anime/hentai source
/// gets Playlist (local create everywhere); account
/// lists sync in beside local ones where the source
/// has them, never hiding either side.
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
      _ => '',
    },
    nsfw: true,
  );
  List<String> labels(StreamingSourceKind kind) => [
    for (final item in streamingMenuFor(src(kind))) item.label,
  ];

  test('§781 every anime/hentai source has Playlist once', () {
    for (final kind in const [
      StreamingSourceKind.anikoto,
      StreamingSourceKind.animeonsen,
      StreamingSourceKind.anipm,
      StreamingSourceKind.hentaila,
      StreamingSourceKind.hanime,
      StreamingSourceKind.hentaiHaven,
    ]) {
      expect(
        labels(kind).where((l) => l == 'Playlist' || l == 'Playlists'),
        hasLength(1),
        reason: '$kind',
      );
      expect(
        streamingModesFor(src(kind)),
        contains(StreamingBrowseMode.playlists),
        reason: '$kind',
      );
    }
  });

  test('§781 local folders are labelled local, per host', () {
    final folders = streamingLocalPlaylistFolders(const [
      'hanime.tv|Wolves',
      'hentaila.com|Other',
    ], src(StreamingSourceKind.hanime));
    expect(folders, hasLength(1));
    expect(folders.single.title, 'Wolves');
    expect(folders.single.category, 'Local playlist');
    expect(folders.single.url, 'fluffy-playlist://Wolves');
  });

  test('§781 account lists merge beside local, deduped', () {
    const account = [
      StreamingEntry(
        title: 'Favourites',
        url: 'https://hentaihaven.xxx/library/lists/favourites/',
        isFolder: true,
        nsfw: true,
      ),
      StreamingEntry(
        title: 'Wolves',
        url: 'https://hentaihaven.xxx/library/lists/wolves/',
        isFolder: true,
        category: '3 videos',
        nsfw: true,
      ),
    ];
    final local = streamingLocalPlaylistFolders(const [
      'hentaihaven.xxx|wolves',
      'hentaihaven.xxx|Local only',
    ], src(StreamingSourceKind.hentaiHaven));
    final merged = streamingMergePlaylistFolders(local, account);
    expect(merged.map((e) => e.title), ['Favourites', 'Wolves', 'Local only']);
    // Same name once, as the account list.
    expect(merged[1].url, contains('/library/lists/wolves/'));
    expect(merged[1].category, '3 videos');
    expect(merged.first.category, 'Account playlist');
    expect(merged.last.category, 'Local playlist');
    // Guest / account failure: local lists still show.
    expect(streamingMergePlaylistFolders(local, const []), hasLength(2));
  });

  test('§781 sync only where the account has playlists', () {
    expect(
      streamingPlaylistsSyncWithAccount(StreamingSourceKind.hentaiHaven),
      isTrue,
    );
    expect(
      streamingPlaylistsSyncWithAccount(StreamingSourceKind.anipm),
      isTrue,
    );
    for (final kind in const [
      StreamingSourceKind.hentaila,
      StreamingSourceKind.hanime,
      StreamingSourceKind.anikoto,
      StreamingSourceKind.animeonsen,
      StreamingSourceKind.twitch,
    ]) {
      expect(streamingPlaylistsSyncWithAccount(kind), isFalse, reason: '$kind');
    }
  });
}
