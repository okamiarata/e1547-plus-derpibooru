import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// §709 (Okami 2026-12-18 23:31 CST): the search
/// button is the yellow bubble at the bottom, like
/// Gallery — no magnifier on top. Corrects the §698
/// reading on Gallery Home/Search/Favourites,
/// Multimedia Gallery/Home, Streaming and Music/Video.
void main() {
  String read(String path) => File(path).readAsStringSync();

  test('§709 Gallery bubble below, same tags prompt', () {
    for (final String path in [
      'lib/post/widget/search/home.dart',
      'lib/post/widget/search/page.dart',
      'lib/post/widget/search/favs.dart',
    ]) {
      expect(
        read(path),
        contains('floatingActionButton: const PostsPageFab()'),
        reason: path,
      );
    }
    expect(
      read('lib/post/widget/search/appbar.dart'),
      isNot(contains('PostsPageSearchButton')),
    );
    expect(
      read('lib/post/widget/search/home.dart'),
      isNot(contains('PostsPageSearchButton')),
    );
    final String fab = read('lib/post/widget/search/widget/fab.dart');
    expect(fab, contains('SearchPromptFab'));
    expect(fab, contains('PostParams.tagsFilterFor('));
    expect(fab, isNot(contains('SearchPromptButton')));
    expect(
      read('lib/tag/widget/search.dart'),
      isNot(contains('class SearchPromptButton')),
    );
  });

  test('§709 Streaming/Multimedia bubble below, no top magnifier', () {
    final String streaming = read('lib/studio/widget/streaming_sources.dart');
    // Streaming browse + Multimedia Gallery source page.
    expect(
      'floatingActionButton: MultimediaSearchFab'.allMatches(streaming),
      hasLength(2),
    );
    expect(streaming, isNot(contains('MultimediaSearchButton')));
    expect(streaming, contains('class MultimediaSearchFab'));
    expect(streaming, contains('FloatingActionButton('));

    final String playlist = read('lib/studio/widget/playlist.dart');
    // Multimedia/Streaming Home (above "+") + Music/Video.
    expect('MultimediaSearchFab('.allMatches(playlist), hasLength(2));
    expect(playlist, isNot(contains('MultimediaSearchButton')));
    expect(playlist, contains('if (_searchOpen)'));
  });
}
