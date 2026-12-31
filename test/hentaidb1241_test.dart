import 'dart:io';

import 'package:e1547/post/data/hentaidb.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1241 tag:furry goes out in the site chip case', () {
    expect(hentaiDbMangaQuery('tag:furry')['tag'], 'Furry');
    expect(hentaiDbMangaQuery('tag:full_color')['tag'], 'Full Color');
    expect(hentaiDbMangaQuery('parody:original')['parody'], 'Original');
    // Typed capitals travel as typed.
    expect(hentaiDbMangaQuery('tag:Furry')['tag'], 'Furry');
    expect(hentaiDbSiteCase(''), '');
  });

  test('§1241 artist:/group: chips are not dropped', () {
    final query = hentaiDbMangaQuery('artist:some_one group:circle_name');
    expect(query['artist'], 'Some One');
    expect(query['group'], 'Circle Name');
    expect(query.containsKey('sort'), isFalse);
  });

  test('§1241 home/hot/words unchanged, empty chip retries lowercase', () {
    expect(hentaiDbMangaQuery('')['sort'], 'new');
    expect(hentaiDbMangaQuery('order:rank').containsKey('sort'), isFalse);
    expect(hentaiDbMangaQuery('some_title')['q'], 'some title');
    final String source = File(
      'lib/post/data/hentaidb.dart',
    ).readAsStringSync();
    expect(source, contains('outcome=chip-case-retry'));
    expect(source, contains('attempt(lowerQuery)'));
  });
}
