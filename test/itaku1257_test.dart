import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1257 (Okami 2026-12-30 19:27 CST, PC build
/// §1222–§1250): Itaku Favorites Failed — no Itaku
/// branch in favorites(), generic e621 route.
void main() {
  test('fav:me resolves preserving chip and maturity', () {
    final ItakuSearchQuery q = itakuSearchQuery('fav:me type:image')
        .withMaturityRatings(const ['SFW', 'Questionable'])
        .withFavUsername('okamiarata');
    expect(q.favUsername, 'okamiarata');
    expect(q.contentType, 'image');
    expect(q.maturityRatings, ['SFW', 'Questionable']);
  });

  test('favorites dispatch has Itaku branch before generic', () {
    final String src = File('lib/post/data/client.dart').readAsStringSync();
    final int fav = src.indexOf('Future<List<Post>> favorites(');
    final int itaku = src.indexOf('if (_isItaku)', fav);
    final int weasyl = src.indexOf('if (_isWeasyl)', fav);
    expect(itaku, greaterThan(fav));
    expect(itaku, lessThan(weasyl));
    expect(src.substring(itaku, weasyl), contains("'fav:\$username'"));
    expect(src, contains('withFavUsername(identity.username)'));
  });
}
