import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1028 Picarto like failed (Okami 2026-12-25 20:08 CST).
void main() {
  test('§1028 Picarto heart hidden, Danbooru intact', () {
    expect(supportsPostFavorite('https://picarto.tv'), isFalse);
    expect(supportsPostFavorite('https://www.picarto.tv'), isFalse);
    expect(supportsPostFavorite('https://e621.net'), isTrue);
    expect(supportsPostFavorite('https://derpibooru.org'), isTrue);
  });

  test('§1028 client throws honest, never Danbooru route', () {
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(client, contains('_throwIfPicarto'));
    expect(client, contains("_throwIfPicarto('Adding server-side favorites')"));
    expect(
      client,
      contains("_throwIfPicarto('Removing server-side favorites')"),
    );
    expect(client, contains('no account like route is verified'));
  });

  test('§1028 no local like invented for Picarto', () {
    final String likes = File(
      'lib/post/widget/detail/widget/likes.dart',
    ).readAsStringSync();
    expect(likes, contains('!isPicartoHost(host)'));
    expect(likes, contains('Bookmarks'));
  });
}
