import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1104 Hanimu Manga Home and Hot identical (Okami
/// 2026-12-27 02:25 CST PC: «Home y Hot son iguales
/// en hanimu de manga»): the app Hot page sends
/// `order:rank` (hot.dart), but the §1097 translator
/// only mapped order:score/favcount/popular to
/// `sort=popular`, so Hot fell through to Home
/// `sort=new`. Verified live guest: /api/manga
/// sort=new and sort=popular return different first
/// pages. Same defect swept in the Manga sisters
/// with a real popular route (nhentai, Comix,
/// BatCave, HentaiDB — whose Home default also
/// overwrote Hot back to sort=new).
void main() {
  test('§1104 Hanimu Hot order:rank is sort=popular', () {
    expect(hanimuSearchQuery('', 1)?['sort'], 'new');
    expect(hanimuSearchQuery('order:rank', 1)?['sort'], 'popular');
    expect(hanimuSearchQuery('order:rank', 2)?['o'], 48);
    expect(hanimuSearchQuery('order:score', 1)?['sort'], 'popular');
  });

  test('§1104 sisters map order:rank to their Hot', () {
    expect(nhentaiListRoute('order:rank', 1)?.query['sort'], 'popular');
    expect(batCaveListUrl('order:rank', 1), 'https://batcave.biz/watched/');
    expect(comixListUrl('order:rank', 1), isNot(comixListUrl('', 1)));
    final String hentaidb = File(
      'lib/post/data/hentaidb.dart',
    ).readAsStringSync();
    expect(hentaidb, contains("lower.contains('rank')"));
    expect(hentaidb, contains('if (!hot && !query.containsKey'));
  });
}
