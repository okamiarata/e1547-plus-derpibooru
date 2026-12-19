import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §705 (Okami 2026-12-18 22:03 CST): anime/hentai nest
/// like manga — series cover folder (portrait tile, not
/// a Feed card), then season folders, then episode
/// cards. Grouping is shared; no series route invented
/// for hentai listings.
void main() {
  StreamingEntry ep(String title, String url, {bool nsfw = false}) =>
      StreamingEntry(
        title: title,
        url: url,
        author: 'Test',
        thumbnailUrl: 'https://cdn.example/cover.jpg',
        nsfw: nsfw,
      );

  test('§705 kinds: anime+hentai series, adult video flat', () {
    for (final StreamingSourceKind kind in [
      StreamingSourceKind.anikoto,
      StreamingSourceKind.animeonsen,
      StreamingSourceKind.anipm,
      StreamingSourceKind.animeav1,
      StreamingSourceKind.anivexa,
      StreamingSourceKind.hanime,
      StreamingSourceKind.hentaila,
      StreamingSourceKind.hentaiHaven,
    ]) {
      expect(streamingKindUsesSeriesFolders(kind), isTrue, reason: '$kind');
    }
    for (final StreamingSourceKind kind in [
      StreamingSourceKind.hentaiser,
      StreamingSourceKind.murrtube,
      StreamingSourceKind.iwara,
      StreamingSourceKind.youtube,
      StreamingSourceKind.twitch,
      StreamingSourceKind.webdav,
    ]) {
      expect(streamingKindUsesSeriesFolders(kind), isFalse, reason: '$kind');
    }
  });

  test('§705 season/episode/series title parsing', () {
    expect(streamingSeasonLabel('Beastars Season 2'), 'Season 2');
    expect(streamingSeasonLabel('Beastars 2nd Season'), 'Season 2');
    expect(streamingSeasonLabel('x S03E04'), 'Season 3');
    expect(streamingSeasonLabel('x Part 2'), 'Part 2');
    expect(streamingSeasonLabel('Beastars'), 'Season 1');
    expect(
      streamingSeriesTitle(
        ep('Beastars Season 2 — Episode 3', 'https://x/watch/b/ep-3'),
      ),
      'Beastars',
    );
    expect(
      streamingEpisodeNumber(
        ep('Episode 12 — Finale', 'https://x/watch/b/ep-12'),
      ),
      12,
    );
  });

  test('§705 anime episodes group to real series folder, deduped', () {
    final List<StreamingEntry> folders = streamingSeriesFolders(
      [
        const StreamingEntry(
          title: 'Beastars',
          url: 'https://anikototv.bz/watch/beastars-zyxna',
          isFolder: true,
          author: 'Anikoto',
          thumbnailUrl: 'https://cdn.example/b.jpg',
        ),
        ep(
          'Beastars — Episode 3',
          'https://anikototv.bz/watch/beastars-zyxna/ep-3',
        ),
        ep('Frieren — Episode 1', 'https://anikototv.bz/watch/frieren-a/ep-1'),
      ],
      kind: StreamingSourceKind.anikoto,
      internalPathFor: (key) => streamingGroupPath(origin: 'home', key: key),
    );
    expect(folders, hasLength(2));
    expect(folders.every((entry) => entry.isFolder), isTrue);
    expect(folders.last.title, 'Frieren');
    expect(folders.last.url, 'https://anikototv.bz/watch/frieren-a');
    expect(folders.last.isGroupFolder, isFalse);
  });

  test('§705 hentai episodes group by series, seasons split', () {
    final List<StreamingEntry> episodes = [
      ep(
        'Moonlit Manor — Episode 2',
        'https://hanime.tv/videos/hentai/moonlit-manor-2',
        nsfw: true,
      ),
      ep(
        'Moonlit Manor — Episode 1',
        'https://hanime.tv/videos/hentai/moonlit-manor-1',
        nsfw: true,
      ),
      ep(
        'Moonlit Manor Season 2 — Episode 1',
        'https://hanime.tv/videos/hentai/moonlit-manor-s2-1',
        nsfw: true,
      ),
      ep(
        'Other Tale — Episode 1',
        'https://hanime.tv/videos/hentai/other-tale-1',
        nsfw: true,
      ),
    ];
    final List<StreamingEntry> folders = streamingSeriesFolders(
      episodes,
      kind: StreamingSourceKind.hanime,
      internalPathFor: (key) => streamingGroupPath(origin: 'home', key: key),
    );
    expect(folders.map((entry) => entry.title), [
      'Moonlit Manor',
      'Other Tale',
    ]);
    expect(folders.first.isGroupFolder, isTrue);
    expect(folders.first.nsfw, isTrue);
    expect(folders.first.category, '3 episodes');
    expect(streamingIsGroupPath(folders.first.url), isTrue);
    expect(streamingGroupPathParams(folders.first.url)['key'], 'moonlit manor');

    final List<StreamingEntry> mine = episodes
        .where((entry) => streamingSeriesKey(entry) == 'moonlit manor')
        .toList();
    final List<StreamingEntry> seasons = streamingSeasonFolders(
      mine,
      pathFor: (label) => streamingGroupPath(
        origin: 'home',
        key: 'moonlit manor',
        season: label,
      ),
    );
    expect(seasons.map((entry) => entry.title), ['Season 1', 'Season 2']);
    expect(seasons.first.category, '2 episodes');
    expect(seasons.every((entry) => entry.isGroupFolder), isTrue);

    final List<StreamingEntry> season1 = streamingEpisodesInSeason(
      mine,
      'Season 1',
    );
    expect(season1.map(streamingEpisodeNumber), [1, 2]);
    expect(
      streamingEpisodesInSeason(mine, 'Season 2').single.title,
      contains('Season 2'),
    );
  });

  test('§705 single-season anime still gets its season folder', () {
    final List<StreamingEntry> seasons = streamingSeasonFolders([
      ep('Episode 1 — Start', 'https://anipm.pk/anime/x/episode-1'),
      ep('Episode 2 — Next', 'https://anipm.pk/anime/x/episode-2'),
    ], pathFor: (label) => 'https://anipm.pk/anime/x#fluffy-season=$label');
    expect(seasons.single.title, 'Season 1');
    expect(seasons.single.category, '2 episodes');
  });

  test('§705 folder tap levels series → seasons → episodes', () {
    expect(
      streamingNextFolderLevel(
        StreamingSourceKind.anikoto,
        StreamingFolderLevel.series,
        isGroupFolder: false,
      ),
      StreamingFolderLevel.seasons,
    );
    expect(
      streamingNextFolderLevel(
        StreamingSourceKind.hanime,
        StreamingFolderLevel.series,
        isGroupFolder: true,
      ),
      StreamingFolderLevel.seasons,
    );
    expect(
      streamingNextFolderLevel(
        StreamingSourceKind.hanime,
        StreamingFolderLevel.seasons,
        isGroupFolder: true,
      ),
      StreamingFolderLevel.episodes,
    );
    expect(
      streamingNextFolderLevel(
        StreamingSourceKind.anivexa,
        StreamingFolderLevel.series,
        isGroupFolder: true,
      ),
      StreamingFolderLevel.episodes,
    );
    expect(
      streamingNextFolderLevel(
        StreamingSourceKind.webdav,
        StreamingFolderLevel.series,
        isGroupFolder: false,
      ),
      StreamingFolderLevel.series,
    );
  });

  test('§705 series URL derivation per anime source', () {
    expect(
      streamingSeriesUrlForEpisode(
        StreamingSourceKind.anipm,
        'https://anipm.pk/anime/beastars-1544-x/episode-3',
      ),
      'https://anipm.pk/anime/beastars-1544-x',
    );
    expect(
      streamingSeriesUrlForEpisode(
        StreamingSourceKind.animeonsen,
        'https://www.animeonsen.xyz/watch/abc?episode=3',
      ),
      'https://www.animeonsen.xyz/details/abc',
    );
    expect(
      streamingSeriesUrlForEpisode(
        StreamingSourceKind.animeav1,
        'https://animeav1.com/ver/beastars-3',
      ),
      'https://animeav1.com/media/beastars',
    );
    expect(
      streamingSeriesUrlForEpisode(
        StreamingSourceKind.hanime,
        'https://hanime.tv/videos/hentai/x-1',
      ),
      isNull,
    );
  });
}
