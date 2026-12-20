import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/harness.dart';

/// §711 (Okami 2026-12-19 00:09 CST): Categories said
/// "Nothing here yet" — home cards of Hanime/Haven/
/// Anikoto carry no category metadata, AniPM genres
/// were dropped, and compound categories never split.
void main() {
  setUpAll(initializeTestApp);

  StreamingEntry entry({
    String title = 'X',
    String category = '',
    String author = '',
  }) => StreamingEntry(
    title: title,
    url: 'https://example.com/$title',
    category: category,
    author: author,
  );

  test('§711 compound categories split, counts are not categories', () {
    final List<StreamingEntry> folders = streamingCategoryFolders([
      entry(title: 'A', category: 'Action / Comedy / SUB'),
      entry(title: 'B', category: 'Action / DUB'),
      entry(title: 'C', category: '12 episodes'),
    ], sourceName: 'AniPM');
    expect(
      folders.map((f) => f.title),
      containsAll(['Action', 'Comedy', 'SUB', 'DUB']),
    );
    expect(folders.map((f) => f.title), isNot(contains('12 episodes')));
    expect(
      folders.firstWhere((f) => f.title == 'Action').category,
      '2 entries',
    );
  });

  test('§711 no metadata falls back to distinct authors', () {
    final List<StreamingEntry> folders = streamingCategoryFolders([
      entry(title: 'A', author: 'Channel One'),
      entry(title: 'B', author: 'Channel Two'),
      entry(title: 'C', author: 'Twitch'),
    ], sourceName: 'Twitch');
    expect(folders.map((f) => f.title), ['Channel One', 'Channel Two']);
  });

  test('§711 AniPM genres reach the entry category', () {
    final List<StreamingEntry> entries = parseAniPmItems(
      {
        'items': [
          {
            'id': 1,
            'title': 'Beastars',
            'routeId': 'beastars-1-x',
            'poster': '/p.jpg',
            'genres': ['Drama', 'Romance'],
            'subCount': 12,
            'dubCount': 0,
          },
        ],
      },
      const StreamingSource(
        name: 'AniPM',
        kind: StreamingSourceKind.anipm,
        baseUrl: 'https://anipm.pk',
      ),
    );
    expect(entries.single.category, 'Drama / Romance / SUB');
    expect(
      streamingCategoryFolders(
        entries,
        sourceName: 'AniPM',
      ).map((f) => f.title),
      containsAll(['Drama', 'Romance', 'SUB']),
    );
  });

  test('§711 published category links parse per source', () {
    const StreamingSource hanime = StreamingSource(
      name: 'Hanime',
      kind: StreamingSourceKind.hanime,
      baseUrl: 'https://hanime.tv',
      nsfw: true,
    );
    final List<StreamingEntry> tags = parseStreamingCategoryLinks(
      '<a href="/browse/tags/milf">x</a> '
      '<a href="/browse/tags/school%20girl">y</a> '
      '<a href="/browse/tags/milf">dup</a>',
      hanime,
    );
    expect(tags.map((f) => f.title), ['Milf', 'School girl']);
    expect(tags.first.url, contains('tag%3Amilf'));

    const StreamingSource anikoto = StreamingSource(
      name: 'Anikoto',
      kind: StreamingSourceKind.anikoto,
      baseUrl: 'https://anikototv.bz/home',
    );
    final List<StreamingEntry> genres = parseStreamingCategoryLinks(
      '<a href="https://anikototv.bz/genre/action">A</a> '
      '<a href="/genre/slice-of-life">S</a>',
      anikoto,
    );
    expect(genres.map((f) => f.title), ['Action', 'Slice of life']);
    expect(genres.first.url, 'https://anikototv.bz/genre/action');
    expect(genres.every((f) => f.isFolder), isTrue);

    const StreamingSource haven = StreamingSource(
      name: 'Hentai Haven',
      kind: StreamingSourceKind.hentaiHaven,
      baseUrl: 'https://hentaihaven.xxx',
      nsfw: true,
    );
    final List<StreamingEntry> cats = parseStreamingCategoryLinks(
      '<a href="/rule34/category/zootopia/">Z</a>',
      haven,
    );
    expect(cats.single.title, 'Zootopia');
    expect(
      cats.single.url,
      'https://hentaihaven.xxx/rule34/category/zootopia/',
    );
  });
}
