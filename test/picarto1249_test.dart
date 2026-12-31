import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §1249 (Okami 2026-12-30 16:52 CST PC Gallery
/// Favorites Failed): no Picarto branch in
/// favorites() meant generic e621
/// `/favorites.json` on picarto.tv. fav:me now
/// follows the nav link in the seeded hidden
/// page; no list route guessed, session intact.
void main() {
  setUpAll(initializeTestApp);

  test('liked rows parse favourited with channel', () {
    final List<Post> posts = picartoPostsFromLikedRows([
      {
        'name': '1/2/123/artwork/work.png',
        'title': 'Work',
        'channel': 'Artist',
        'id': 'a1',
      },
      {'name': '', 'title': 'Bad', 'channel': '', 'id': ''},
    ]);
    expect(posts, hasLength(1));
    expect(posts.single.isFavorited, isTrue);
    expect(posts.single.uploaderName, 'Artist');
    expect(posts.single.file, contains('/gallery/1/2/123/artwork/work.png'));
  });

  test('script follows nav link, never following', () {
    final String script = picartoFavoritesScript(1);
    expect(script, contains('liked|favorites'));
    expect(script, contains('following|followers'));
    expect(script, contains('images.picarto.tv/gallery/'));
    expect(script, isNot(contains('/favorites.json')));
  });

  test('favorites branch wired before generic route', () {
    final String client = File(
      'lib/post/data/client.dart',
    ).readAsStringSync();
    final int favStart = client.indexOf('Future<List<Post>> favorites({');
    final int branch = client.indexOf('if (_isPicarto) {', favStart);
    final int generic = client.indexOf("'/favorites.json'", favStart);
    expect(branch, greaterThan(0));
    expect(branch, lessThan(generic));
    expect(client, contains("tags.trim() == 'fav:me'"));
    expect(client, contains('picartoFavoritesScript(pageNumber)'));
  });
}
