import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §778 (Okami 2026-12-20 00:56 CST): HentaiLa guest
/// «No hay nada en playlists». The highlighted section
/// is Status / Mis Listas (local Playlist joined in §781)
/// and it was a bare empty state: no menu offered
/// setting a status, and Completado/Pausado did not
/// exist locally. Status now always shows its local
/// lists with counts, guest included.
void main() {
  const StreamingSource hentaila = StreamingSource(
    name: 'HentaiLa',
    kind: StreamingSourceKind.hentaila,
    baseUrl: 'https://hentaila.com',
    nsfw: true,
  );

  test('§778/§781 HentaiLa menu is Status + local Playlist', () {
    final List<String> labels = [
      for (final item in streamingMenuFor(hentaila)) item.label,
    ];
    expect(labels, [
      'Home',
      'Hot',
      'Random',
      'Categories',
      'Search',
      'Subscriptions',
      'Status',
      'Playlist',
      'Bookmarks',
    ]);
  });

  test('§778 Mis Listas folders always show, with counts', () {
    final List<StreamingEntry> folders = streamingStatusFolders(
      hentaila,
      counts: const {
        StreamingWatchStatus.watching: 2,
        StreamingWatchStatus.completed: 1,
      },
    );
    expect(folders.map((e) => e.title), [
      'Todo',
      'Viendo',
      'Por Ver',
      'Completado',
      'Pausado',
      'Descartado',
    ]);
    expect(folders.map((e) => e.url), [
      'fluffy-status://all',
      'fluffy-status://watching',
      'fluffy-status://planToWatch',
      'fluffy-status://completed',
      'fluffy-status://onHold',
      'fluffy-status://dropped',
    ]);
    expect(folders.every((e) => e.isFolder), isTrue);
    expect(folders.first.category, 'Mis Listas · 3');
    expect(folders[1].category, 'Mis Listas · 2');
    expect(folders[3].category, 'Mis Listas · 1');
    expect(folders[4].category, 'Mis Listas · 0');
    // Guest with nothing saved still gets the lists,
    // never a bare empty state.
    expect(streamingStatusFolders(hentaila), hasLength(6));
  });

  test('§778 defined statuses per source, nothing invented', () {
    expect(streamingStatusesFor(StreamingSourceKind.hentaila), [
      StreamingWatchStatus.watching,
      StreamingWatchStatus.planToWatch,
      StreamingWatchStatus.completed,
      StreamingWatchStatus.onHold,
      StreamingWatchStatus.dropped,
    ]);
    expect(streamingStatusesFor(StreamingSourceKind.anipm), [
      StreamingWatchStatus.watching,
      StreamingWatchStatus.completed,
    ]);
    expect(
      streamingStatusesFor(StreamingSourceKind.anikoto),
      isNot(contains(StreamingWatchStatus.rewatching)),
    );
    // §780 supersedes: Hanime now has full local Status.
    expect(streamingStatusesFor(StreamingSourceKind.hanime), hasLength(5));
    expect(StreamingWatchStatus.completed.tag, 'status:completed');
    expect(StreamingWatchStatus.onHold.label, 'On hold');
  });

  test('§778 series/episode can take a status, folders cannot', () {
    const StreamingEntry episode = StreamingEntry(
      title: 'Wolf Series — Episode 1',
      url: 'https://hentaila.com/media/wolf-series/1',
      nsfw: true,
    );
    expect(
      streamingEntryCanSetStatus(episode, StreamingSourceKind.hentaila),
      isTrue,
    );
    final StreamingEntry seriesFolder = StreamingEntry(
      title: 'Wolf Series',
      url: streamingGroupPath(origin: 'home', key: 'wolf series'),
      isFolder: true,
      isGroupFolder: true,
      nsfw: true,
    );
    expect(
      streamingEntryCanSetStatus(seriesFolder, StreamingSourceKind.hentaila),
      isTrue,
    );
    final StreamingEntry seasonFolder = StreamingEntry(
      title: 'Season 1',
      url: streamingGroupPath(
        origin: 'home',
        key: 'wolf series',
        season: 'Season 1',
      ),
      isFolder: true,
      isGroupFolder: true,
      nsfw: true,
    );
    expect(
      streamingEntryCanSetStatus(seasonFolder, StreamingSourceKind.hentaila),
      isFalse,
    );
    for (final StreamingEntry folder in streamingStatusFolders(hentaila)) {
      expect(
        streamingEntryCanSetStatus(folder, StreamingSourceKind.hentaila),
        isFalse,
        reason: folder.title,
      );
    }
    const StreamingEntry genre = StreamingEntry(
      title: 'Ecchi',
      url: 'https://hentaila.com/catalogo?genre=ecchi',
      isFolder: true,
      nsfw: true,
    );
    expect(
      streamingEntryCanSetStatus(genre, StreamingSourceKind.hentaila),
      isFalse,
    );
  });

  test('§778 status rows keep Completado/Pausado', () {
    List<String> rows = streamingStatusRowsWith(
      const [],
      StreamingWatchStatus.completed,
      host: 'hentaila.com',
      url: 'https://hentaila.com/media/wolf-series/1',
    );
    expect(
      streamingStatusFor(
        rows,
        host: 'hentaila.com',
        url: 'https://hentaila.com/media/wolf-series/1',
      ),
      StreamingWatchStatus.completed,
    );
    rows = streamingStatusRowsWith(
      rows,
      StreamingWatchStatus.onHold,
      host: 'hentaila.com',
      url: 'https://hentaila.com/media/wolf-series/1',
    );
    expect(rows, hasLength(1));
    expect(
      streamingStatusFor(
        rows,
        host: 'hentaila.com',
        url: 'https://hentaila.com/media/wolf-series/1',
      ),
      StreamingWatchStatus.onHold,
    );
  });
}
