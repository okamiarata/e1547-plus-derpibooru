import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1054 TMOHentai like Failed (Okami 2026-12-25
/// 21:59 CST): «Esta dando error tmohentai al dar
/// like», Failed to add Post to favorites.
void main() {
  test('§1054 TMOHentai heart hidden, synced intact', () {
    expect(supportsPostFavorite('https://tmohentai.app'), isFalse);
    expect(supportsPostFavorite('https://www.tmohentai.app'), isFalse);
    // Read-only manga siblings swept: same Failed.
    expect(supportsPostFavorite('https://hentaidb.xyz'), isFalse);
    expect(supportsPostFavorite('https://comix.ws'), isFalse);
    expect(supportsPostFavorite('https://batcave.biz'), isFalse);
    // Account-synced hearts stay.
    expect(supportsPostFavorite('https://nhentai.net'), isTrue);
    expect(supportsPostFavorite('https://myhentaigallery.com'), isTrue);
    expect(supportsPostFavorite('https://e621.net'), isTrue);
  });

  test('§1054 client throws honest, Bookmarks no local like', () {
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(
      client,
      contains("_throwIfTmoHentai('Adding server-side favorites')"),
    );
    expect(
      client,
      contains("_throwIfTmoHentai('Removing server-side favorites')"),
    );
    expect(client, contains('Use local bookmarks'));
    final String likes = File(
      'lib/post/widget/detail/widget/likes.dart',
    ).readAsStringSync();
    expect(likes, contains('!isTmoHentaiHost(host)'));
    expect(likes, contains('Bookmarks'));
  });

  test('§1054 bloqueo loli/shota intacto', () {
    final String tmo = File('lib/post/data/tmohentai.dart').readAsStringSync();
    expect(tmo.toLowerCase(), contains('loli'));
    expect(tmo.toLowerCase(), contains('shota'));
  });
}
