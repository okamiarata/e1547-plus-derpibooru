import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §779 (Okami 2026-12-20 00:58 CST): HentaiLa signed
/// in had no Subscriptions or Bookmarks in the menu
/// and no card option to save a bookmark. Both are
/// local sections like the sister sources.
void main() {
  const StreamingSource hentaila = StreamingSource(
    name: 'HentaiLa',
    kind: StreamingSourceKind.hentaila,
    baseUrl: 'https://hentaila.com',
    nsfw: true,
  );

  test('§779 HentaiLa menu has Subscriptions and Bookmarks', () {
    final List<StreamingMenuItem> menu = streamingMenuFor(hentaila);
    expect(menu.map((item) => item.label), [
      'Home',
      'Hot',
      'Random',
      'Categories',
      'Search',
      'Subscriptions',
      'Status',
      // §781: local Playlist joins HentaiLa.
      'Playlist',
      'Bookmarks',
    ]);
    expect(
      menu.map((item) => item.mode),
      containsAll([
        StreamingBrowseMode.subscriptions,
        StreamingBrowseMode.bookmarks,
      ]),
    );
    // Drawer: both sections visible for HentaiLa only
    // in its own family menu, never duplicated.
    for (final StreamingMenuItem item in menu) {
      expect(
        streamingDrawerSectionVisible(
          activeKind: StreamingSourceKind.hentaila,
          activeCategory: null,
          family: StreamingMenuFamily.series,
          item: item,
        ),
        isTrue,
        reason: item.label,
      );
    }
    final List<String> paths = streamingDrawerOrderFor(
      StreamingSourceKind.hentaila,
      null,
    );
    expect(paths.toSet(), hasLength(paths.length));
    expect(paths, contains('/streaming/series/subscriptions'));
    expect(paths, contains('/streaming/series/bookmarks'));
  });

  test('§779 series folder saves as local bookmark/subscription', () {
    final StreamingEntry seriesFolder = StreamingEntry(
      title: 'Wolf Series',
      url: streamingGroupPath(origin: 'home', key: 'wolf series'),
      isFolder: true,
      isGroupFolder: true,
      thumbnailUrl: 'https://cdn.hentaila.com/covers/1.jpg',
      nsfw: true,
    );
    // The card/folder menu offers Bookmark + Subscribe
    // locally for exactly these entries.
    expect(
      streamingEntryCanSetStatus(seriesFolder, StreamingSourceKind.hentaila),
      isTrue,
    );
    final item = streamingPersonalItem(
      StreamingEntry(
        title: seriesFolder.title,
        url: seriesFolder.url,
        thumbnailUrl: seriesFolder.thumbnailUrl,
        nsfw: true,
      ),
      source: hentaila,
      extraTags: const ['bookmark'],
    );
    expect(item, isNotNull);
    expect(item!.isStreaming, isTrue);
    expect(item.sourceHost, 'hentaila.com');
    expect(item.tags, contains('bookmark'));
    expect(item.watchLater, isFalse);
  });
}
