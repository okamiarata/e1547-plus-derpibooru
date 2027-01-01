import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/data/mygallery.dart';
import 'package:flutter_test/flutter_test.dart';

// §1311 HAR enmienda (Okami 2026-12-31 14:53 CST):
// myhentaigallery-following.har + -favourites.har
// (sanitized, no Cookie header to inspect).
class _Adapter implements HttpClientAdapter {
  _Adapter(this.body);
  final String body;
  final List<String> urls = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    urls.add(options.uri.toString());
    return ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: ['text/html'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

// §1331: real HAR shape — #favorites is the
// heading only, cards in the following sibling
// .comic-listing (the old fixture nested them
// inside the section, hiding the empty bug).
const String _favPage2 =
    '<title>cuenta1\'s Profile – Page 2</title>'
    '<a href="/logout">Log out</a>'
    '<div class="col-main">'
    '<div id="favorites" class="profile-favorites-heading">'
    '<h2>Favorites</h2></div>'
    '<div class="comic-listing"><ul class="comics-grid clear">'
    '<li class="item"><div class="comic-inner">'
    '<a href="/a/59462"><img src="https://img.myhentaicomics.com/mhc/images/Obra/thumbnail/1.jpg"></a>'
    '<div class="comic-info"><h2 class="comic-name">Obra fav</h2></div>'
    '</div></li></ul></div>'
    '<a href="/user/cuenta1/profile/3">3</a></div>';

const String _followingFeed =
    '<h1>Following</h1><h2>Latest comics</h2>'
    '<a href="/logout">Log out</a>'
    '<a href="/user/cuenta1/profile">Me</a>'
    '<div class="item"><div class="comic-inner">'
    '<a href="/a/59462"><img src="https://img.myhentaicomics.com/mhc/images/Obra/thumbnail/1.jpg"></a>'
    '<div class="comic-info"><h2 class="comic-name">Obra feed</h2></div>'
    '</div></div>';

void main() {
  test('§1311 HAR favourites paginate profile/N', () {
    expect(
      myGalleryFavoritesProfileUrl('https://myhentaigallery.com', 'cuenta1'),
      'https://myhentaigallery.com/user/cuenta1/profile#favorites',
    );
    expect(
      myGalleryFavoritesProfileUrl(
        'https://myhentaigallery.com',
        'cuenta1',
        page: 2,
      ),
      'https://myhentaigallery.com/user/cuenta1/profile/2#favorites',
    );
    expect(myGalleryFavoritesSection(_favPage2), contains('/a/59462'));
  });

  test('§1311 HAR fav:me page 2 reads profile/2', () async {
    final adapter = _Adapter(_favPage2);
    final dio = Dio()..httpClientAdapter = adapter;
    final posts = await myGallerySearch(
      dio,
      'myhentaigallery.com',
      tags: 'fav:me',
      page: 2,
      sessionHeaders: const {'cookie': 'session=abc'},
      username: 'cuenta1',
    );
    expect(adapter.urls.single, contains('/user/cuenta1/profile/2'));
    expect(posts, hasLength(1));
    expect(posts.single.isFavorited, isTrue);
  });

  test('§1311 HAR following is a works feed, not artists', () async {
    expect(
      parseMyGalleryFollowing(
        _followingFeed,
        'myhentaigallery.com',
        exclude: 'cuenta1',
      ),
      isEmpty,
    );
    expect(myGalleryFollowingScript(), contains('comic-inner'));
    final adapter = _Adapter(_followingFeed);
    final dio = Dio()..httpClientAdapter = adapter;
    final posts = await myGallerySearch(
      dio,
      'myhentaigallery.com',
      tags: 'following:me',
      sessionHeaders: const {'cookie': 'session=abc'},
      username: 'cuenta1',
    );
    expect(adapter.urls.single, contains('/user/following'));
    expect(posts, hasLength(1));
  });
}
