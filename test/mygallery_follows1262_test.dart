import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/data/mygallery.dart';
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
    return ResponseBody.fromString(
      '<h1>Following</h1>'
      '<a href="/user/following">Following</a>'
      '<a href="/user/cuenta1/profile">Me</a>'
      '<a href="/user/artista1/profile"><img src="/avatars/a1.jpg">Artista1</a>'
      '<a href="/user/artista1">dup</a>'
      '<a href="https://evil.example/user/otro">Otro</a>'
      '<a href="/user/artista2">Artista2</a>',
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
  test('§1262 follows URL both sisters', () {
    expect(
      myGalleryFollowingUrl('https://myhentaigallery.com'),
      'https://myhentaigallery.com/user/following',
    );
    expect(
      myGalleryFollowingUrl('https://mymangagallery.com'),
      'https://mymangagallery.com/user/following',
    );
    expect(myGalleryFollowingScript(), contains(r'\/user\/'));
  });

  test('§1262 follows Dio leg parses, dedupes, excludes own', () async {
    final adapter = _Adapter();
    final dio = Dio()..httpClientAdapter = adapter;
    final follows = await myGalleryFollows(
      dio,
      'myhentaigallery.com',
      sessionHeaders: {'cookie': 'session=abc'},
      username: 'cuenta1',
    );
    expect(follows.map((f) => f.username), ['artista1', 'artista2']);
    expect(
      follows.first.avatarUrl,
      'https://myhentaigallery.com/avatars/a1.jpg',
    );
    expect(adapter.urls, ['https://myhentaigallery.com/user/following']);
  });
}
