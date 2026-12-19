import 'package:e1547/app/data/navigation.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §708 (Okami 2026-12-18 22:49-23:20 CST): menus per
/// source family — Live, anime/hentai, video — plus
/// the Manga / Series drawer menu.
void main() {
  StreamingSource src(StreamingSourceKind kind) => StreamingSource(
    name: kind.name,
    kind: kind,
    baseUrl: streamingPreset(kind).defaultUrl,
  );

  List<String> labels(StreamingSourceKind kind) => [
    for (final StreamingMenuItem item in streamingMenuFor(src(kind)))
      item.label,
  ];

  test('§708 live menu exact order', () {
    for (final StreamingSourceKind kind in [
      StreamingSourceKind.twitch,
      StreamingSourceKind.kick,
      StreamingSourceKind.picarto,
    ]) {
      expect(labels(kind), [
        'Home',
        'Categories',
        'Search',
        'Subscriptions',
        'Following',
        'My Categories',
        'Clips',
        'Profile',
      ], reason: '$kind');
    }
  });

  test('§708 anime/hentai menu exact order, Haven +R34', () {
    expect(labels(StreamingSourceKind.anikoto), [
      'Home',
      'Hot',
      'Recommended',
      'Random',
      'Categories',
      'Genres',
      'Search',
      'Playlist',
      'Favourites',
      'Following',
      'Weekly',
      'Watch2gether',
      'Status',
      'Profile',
    ]);
    final List<String> haven = labels(StreamingSourceKind.hentaiHaven);
    expect(haven, contains('R34'));
    expect(haven.indexOf('R34'), haven.indexOf('Genres') + 1);
    expect(labels(StreamingSourceKind.hanime), isNot(contains('R34')));
  });

  test('§708 video menu exact order', () {
    for (final StreamingSourceKind kind in [
      StreamingSourceKind.youtube,
      StreamingSourceKind.tiktok,
      StreamingSourceKind.pornhub,
    ]) {
      expect(labels(kind), [
        'Home',
        'Search',
        'Subscriptions',
        'Following',
        'Favourites',
        'Profile',
        'Playlists',
      ], reason: '$kind');
    }
  });

  test('§708 manga drawer destinations exist', () {
    final Set<String?> paths = {
      for (final destination in rootDestintations) destination.path,
    };
    for (final String path in [
      '/',
      '/hot',
      '/manga/random',
      '/manga/categories',
      '/search',
      '/favorites',
      '/subscriptions',
      '/bookmarks',
      '/manga/following',
      '/manga/status',
      '/manga/collections',
      '/profile',
      '/timeline',
    ]) {
      expect(paths, contains(path), reason: path);
    }
  });
}
