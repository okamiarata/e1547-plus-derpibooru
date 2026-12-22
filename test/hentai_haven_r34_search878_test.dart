// §878 (Okami 2026-12-21 17:57-17:58 CST probando
// §877): «Los animes si se reproducen pero los
// videos de r34 dan error en hentai haven» + «Da
// este error al buscar tambien» (search «futa»).
import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  StreamingEntry entry(String title, String url, {bool folder = false}) =>
      StreamingEntry(
        title: title,
        url: url,
        author: 'Hentai Haven',
        isFolder: folder,
        nsfw: true,
      );

  test('R34 videos pass through playable, never series folders', () {
    final List<StreamingEntry> out = streamingSeriesFolders(
      [
        entry(
          'Categories',
          'https://hentaihaven.xxx/rule34/categories/',
          folder: true,
        ),
        entry(
          'Rampant Reptilians [Hoovesart]',
          'https://hentaihaven.xxx/rule34/video/rampant-reptilians/',
        ),
        entry('Some Series', 'https://hentaihaven.xxx/watch/some-series/'),
        entry(
          'From Behind Furry 2 [sruto]',
          'https://hentaihaven.xxx/rule34/video/from-behind-furry-2/',
        ),
        entry(
          'From Behind Furry 3 [sruto]',
          'https://hentaihaven.xxx/rule34/video/from-behind-furry-3/',
        ),
      ],
      kind: StreamingSourceKind.hentaiHaven,
      internalPathFor: (key) => streamingGroupPath(origin: 'home', key: key),
    );
    // Listing order kept; only the anime series is a
    // folder, R34 videos stay playable entries.
    expect(out.map((e) => e.title), [
      'Categories',
      'Rampant Reptilians [Hoovesart]',
      'Some Series',
      'From Behind Furry 2 [sruto]',
      'From Behind Furry 3 [sruto]',
    ]);
    expect(out.where((e) => e.isFolder).map((e) => e.title), [
      'Categories',
      'Some Series',
    ]);
    expect(out.any((e) => streamingIsGroupPath(e.url)), isFalse);
    expect(
      hentaiHavenRule34VideoUrl('https://hentaihaven.xxx/rule34/video/x-y/'),
      isTrue,
    );
    expect(
      hentaiHavenRule34VideoUrl('https://hentaihaven.xxx/rule34/tag/furry/'),
      isFalse,
    );
    expect(
      hentaiHavenRule34VideoUrl('https://hentaihaven.xxx/watch/x/'),
      isFalse,
    );
  });

  test('R34 video page is an embedded episode page', () {
    expect(
      isEpisodePageUrl('https://hentaihaven.xxx/rule34/video/some-video/'),
      isTrue,
    );
    expect(isEpisodePageUrl('https://hentaihaven.xxx/watch/some/'), isTrue);
    expect(
      isEpisodePageUrl('https://hentaihaven.xxx/rule34/tag/furry/'),
      isFalse,
    );
    const StreamingSource haven = StreamingSource(
      name: 'Hentai Haven',
      kind: StreamingSourceKind.hentaiHaven,
      baseUrl: 'https://hentaihaven.xxx',
      nsfw: true,
    );
    final List<StreamingEntry> single = parseAdultEpisodeCards(
      '<a href="https://hentaihaven.xxx/rule34/video/some-video/">v</a>',
      haven,
    );
    expect(
      single.single.url,
      'https://hentaihaven.xxx/rule34/video/some-video/',
    );
  });

  test('search rail check: genre results are not the latest rail', () {
    final List<StreamingEntry> latest = [
      entry('Latest One', 'https://hentaihaven.xxx/watch/latest-one/'),
      entry('Latest Two', 'https://hentaihaven.xxx/watch/latest-two/'),
    ];
    // Titles without the term, set different from
    // Home latest: real genre results.
    final List<StreamingEntry> results = [
      entry('Genre Result', 'https://hentaihaven.xxx/watch/genre-result/'),
    ];
    expect(hentaiHavenSearchIsLatestRail(results, latest), isFalse);
    expect(hentaiHavenSearchIsLatestRail(latest, latest), isTrue);
    expect(hentaiHavenSearchIsLatestRail(const [], latest), isFalse);
  });

  test('search term naming a genre resolves to that genre', () {
    final List<StreamingEntry> genres = [
      entry(
        'Futanari',
        'https://hentaihaven.xxx/series/futanari/',
        folder: true,
      ),
      entry('Furry', 'https://hentaihaven.xxx/series/furry/', folder: true),
    ];
    expect(hentaiHavenGenreForQuery(genres, 'futa')?.title, 'Futanari');
    expect(hentaiHavenGenreForQuery(genres, 'furry')?.title, 'Furry');
    expect(hentaiHavenGenreForQuery(genres, 'some title'), isNull);
    expect(hentaiHavenGenreForQuery(genres, 'fu'), isNull);
  });

  test('search wiring: rail compare + genre fallback', () {
    final String data = File(
      'lib/studio/data/streaming_sources.dart',
    ).readAsStringSync();
    expect(data, contains('hentaiHavenSearchIsLatestRail(found, latest)'));
    expect(data, contains('hentaiHavenGenreForQuery(genres, query)'));
    expect(data, contains('hentaiHavenRule34VideoUrl(entry.url)'));
  });
}
