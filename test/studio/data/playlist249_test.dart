import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

PlaylistItem item(
  String title, {
  DateTime? createdAt,
  List<String> tags = const [],
  bool liked = false,
}) => PlaylistItem(
  title: title,
  mediaKind: PlaylistMediaKind.audio,
  sourceKind: PlaylistSourceKind.link,
  tags: tags,
  liked: liked,
  createdAt: createdAt,
);

void main() {
  group('§249 Playlist metadata', () {
    test('sorts by name and date, both directions', () {
      final items = [
        item('Beta', createdAt: DateTime(2026, 12, 2)),
        item('alpha', createdAt: DateTime(2026, 12, 1)),
      ];
      expect(sortPlaylistItems(items, PlaylistSort.name).map((e) => e.title), [
        'alpha',
        'Beta',
      ]);
      expect(
        sortPlaylistItems(
          items,
          PlaylistSort.date,
          ascending: false,
        ).map((e) => e.title),
        ['Beta', 'alpha'],
      );
    });

    test('search matches name, tag and folder', () {
      final song = item('Moon Song', tags: ['lofi', 'night']);
      expect(playlistItemMatches(song, 'moon'), isTrue);
      expect(playlistItemMatches(song, 'LOFI'), isTrue);
      expect(
        playlistItemMatches(song, 'chill', folderName: 'Chill Mix'),
        isTrue,
      );
      expect(playlistItemMatches(song, 'rock'), isFalse);
    });

    test('row round-trips liked/tags/cover', () {
      final parsed = PlaylistItem.fromRow({
        'id': 3,
        'title': 'Song',
        'media_kind': 'audio',
        'source_kind': 'link',
        'liked': 1,
        'tags': '["lofi","night"]',
        'cover_path': '/tmp/cover.png',
        'created_at': '2026-12-13T00:00:00.000',
      });
      expect(parsed.liked, isTrue);
      expect(parsed.tags, ['lofi', 'night']);
      expect(parsed.coverPath, '/tmp/cover.png');
      expect(parsed.createdAt, DateTime(2026, 12, 13));
    });
  });
}
