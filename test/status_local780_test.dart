import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §780 (Okami 2026-12-20 01:00 CST): «Hay que agregar
/// la seccion de status en local para las fuentes de
/// anime o hentai que no las tengan». Audit: Anikoto,
/// AnimeOnsen, AniPM and HentaiLa already had Status;
/// Hanime and Hentai Haven did not. They gain the full
/// local lists on the §778 engine; real per-source
/// statuses stay exactly as defined.
void main() {
  StreamingSource src(StreamingSourceKind kind) => StreamingSource(
    name: kind.name,
    kind: kind,
    baseUrl: switch (kind) {
      StreamingSourceKind.hanime => 'https://hanime.tv',
      StreamingSourceKind.hentaiHaven => 'https://hentaihaven.xxx',
      _ => '',
    },
    nsfw: true,
  );
  List<String> labels(StreamingSourceKind kind) => [
    for (final item in streamingMenuFor(src(kind))) item.label,
  ];

  test('§780 every anime/hentai source has Status once', () {
    for (final kind in const [
      StreamingSourceKind.anikoto,
      StreamingSourceKind.animeonsen,
      StreamingSourceKind.anipm,
      StreamingSourceKind.hentaila,
      StreamingSourceKind.hanime,
      StreamingSourceKind.hentaiHaven,
    ]) {
      expect(
        labels(kind).where((l) => l == 'Status'),
        hasLength(1),
        reason: '$kind',
      );
      expect(streamingStatusesFor(kind), isNotEmpty, reason: '$kind');
      expect(
        streamingModesFor(src(kind)),
        contains(StreamingBrowseMode.status),
        reason: '$kind',
      );
    }
  });

  test('§780 Hanime/Hentai Haven menus gain Status only', () {
    expect(labels(StreamingSourceKind.hanime), [
      'Home',
      'Hot',
      'Random',
      'Categories',
      'Search',
      'Status',
      // §781: local Playlist joins too.
      'Playlist',
      'Bookmarks',
    ]);
    expect(labels(StreamingSourceKind.hentaiHaven), [
      'Home',
      'Hot',
      'Random',
      'Categories',
      'Search',
      'R34',
      'Playlist',
      'Favourites',
      'Status',
      'Bookmarks',
      'Profile',
    ]);
  });

  test('§780 local lists complete, real ones untouched', () {
    const local = [
      StreamingWatchStatus.watching,
      StreamingWatchStatus.planToWatch,
      StreamingWatchStatus.completed,
      StreamingWatchStatus.onHold,
      StreamingWatchStatus.dropped,
    ];
    expect(streamingStatusesFor(StreamingSourceKind.hanime), local);
    expect(streamingStatusesFor(StreamingSourceKind.hentaiHaven), local);
    // AniPM keeps only its real Viendo/Completado and
    // Anikoto keeps no Rewatching.
    expect(streamingStatusesFor(StreamingSourceKind.anipm), [
      StreamingWatchStatus.watching,
      StreamingWatchStatus.completed,
    ]);
    expect(
      streamingStatusesFor(StreamingSourceKind.anikoto),
      isNot(contains(StreamingWatchStatus.rewatching)),
    );
    // Non-anime/hentai sources gain nothing.
    expect(streamingStatusesFor(StreamingSourceKind.twitch), isEmpty);
    expect(labels(StreamingSourceKind.twitch), isNot(contains('Status')));
  });

  test('§780 folders and card menu work on the new sources', () {
    for (final kind in const [
      StreamingSourceKind.hanime,
      StreamingSourceKind.hentaiHaven,
    ]) {
      final folders = streamingStatusFolders(
        src(kind),
        counts: const {StreamingWatchStatus.watching: 1},
      );
      expect(folders.map((e) => e.title), [
        'All',
        'Watching',
        'Plan to watch',
        'Completed',
        'On hold',
        'Dropped',
      ], reason: '$kind');
      expect(folders.first.category, 'Status · 1', reason: '$kind');
      const episode = StreamingEntry(
        title: 'Wolf Series — Episode 1',
        url: 'https://example.invalid/videos/wolf-1',
        nsfw: true,
      );
      expect(
        streamingEntryCanSetStatus(episode, kind),
        isTrue,
        reason: '$kind',
      );
      for (final folder in folders) {
        expect(
          streamingEntryCanSetStatus(folder, kind),
          isFalse,
          reason: '$kind ${folder.title}',
        );
      }
      // No defined account URL: Status stays local,
      // never routed to a faked account page.
      expect(
        streamingDefinedSectionUrl(src(kind), StreamingBrowseMode.status),
        isNull,
        reason: '$kind',
      );
    }
  });
}
