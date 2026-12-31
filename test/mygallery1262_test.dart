import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/data/mygallery.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

class _Adapter implements HttpClientAdapter {
  final List<String> urls = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    urls.add(options.uri.toString());
    final String body = options.uri.path == '/'
        ? '<a href="/modify/favorite/9?gallery_id=9">Favorites</a>'
              '<a href="/user/favorites">My Favorites</a>'
        : '<a href="/z/9"><img alt="Obra" '
              'src="https://cdn.example/images/Obra/thumbnail/1.jpg">'
              '</a><a href="/z/9">Obra</a>';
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

void main() {
  tearDown(() {
    websitePageScriptRunner = null;
    websiteDocumentReader = null;
  });

  test('§1262 favorites link skips toggle, same host only', () {
    expect(
      myGalleryFavoritesLink(
        '<a href="/modify/favorite/9">Favorites</a>'
        '<a href="https://evil.example/favorites">Favorites</a>'
        '<a href="/user/favorites">My Favorites</a>',
        'https://mymangagallery.com',
      ),
      'https://mymangagallery.com/user/favorites',
    );
  });

  test('§1262 fav:me Dio leg, runner never needed', () async {
    final adapter = _Adapter();
    final dio = Dio()..httpClientAdapter = adapter;
    final posts = await myGallerySearch(
      dio,
      'mymangagallery.com',
      tags: 'fav:me',
      sessionHeaders: {'cookie': 'session=abc'},
    );
    expect(posts, hasLength(1));
    expect(posts.single.isFavorited, isTrue);
    expect(adapter.urls, [
      'https://mymangagallery.com/',
      'https://mymangagallery.com/user/favorites',
    ]);
  });

  test('§1262 profile #favorites shape, section only', () {
    expect(
      myGalleryFavoritesProfileUrl(
        'https://mymangagallery.com',
        'some user',
      ),
      isNull,
    );
    expect(
      myGalleryFavoritesProfileUrl(
        'https://mymangagallery.com',
        'cuenta1',
      ),
      'https://mymangagallery.com/user/cuenta1/profile#favorites',
    );
    expect(
      myGalleryFavoritesLink(
        '<a href="/user/cuenta1/profile#favorites">Profile</a>',
        'https://mymangagallery.com',
      ),
      'https://mymangagallery.com/user/cuenta1/profile#favorites',
    );
    final String section = myGalleryFavoritesSection(
      '<div id="uploads"><a href="/z/1">Upload</a></div>'
      '<div id="favorites"><a href="/z/2">Fav</a></div>',
    );
    expect(section, contains('/z/2'));
    expect(section, isNot(contains('/z/1')));
    expect(
      myGalleryFavoritesScript('z'),
      contains('a[href\$="#favorites"]'),
    );
    // §1261/§1262 enmienda 19:42 CST: sister
    // MyHentaiGallery, same profile tab shape on
    // its own host/prefix, username from identity.
    expect(
      myGalleryFavoritesProfileUrl(
        'https://myhentaigallery.com',
        'cuenta1',
      ),
      'https://myhentaigallery.com/user/cuenta1/profile#favorites',
    );
    expect(
      myGalleryFavoritesScript('a'),
      contains('/a/[0-9]+'),
    );
  });

  test('§1262 runner script bounded under its timeout', () {
    final String script = myGalleryFavoritesScript('z');
    expect(script, contains('Date.now() + 12000'));
    expect(script, contains('ctrl.abort(); }, 10000'));
    expect(script, contains('fetch(link.href'));
    expect(jsonEncode(script), isNot(contains('link.click')));
  });
}
