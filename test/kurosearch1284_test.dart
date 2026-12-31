import 'package:e1547/post/data/rule34.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1284 (Okami 2026-12-31 10:25 CST): Kurosearch
/// favourites still did not sync — they are the
/// kurosearch.com/favourites ones, stored in the
/// browser profile IndexedDB `favourite_posts`
/// (HAR chunks), not the rule34 account fav:<id>
/// list §1260 read.
void main() {
  test('§1284 sync script reads the site store', () {
    expect(kurosearchFavouritesSyncScript, contains('indexedDB'));
    expect(
      kurosearchFavouritesSyncScript,
      contains('favourite_posts'),
    );
    expect(kurosearchFavouritesSyncScript, contains('getAll'));
  });

  test('§1284 parse keeps ids deduped, drops junk', () {
    final parsed = kurosearchFavouritesSyncParse({
      'outcome': 'ok',
      'ids': [30, '20', 30, 0, -1, 'x', null],
    });
    expect(parsed.outcome, 'ok');
    expect(parsed.ids, [30, 20]);
    expect(kurosearchFavouritesSyncParse('nope').ids, isEmpty);
    expect(kurosearchFavouritesSyncParse(null).outcome, 'error');
  });

  test('§1284 merge appends site ids after app likes', () async {
    final favourites = KurosearchFavourites.instance;
    await favourites.setFavourite('1284', 9, favourite: true);
    final merged = await favourites.mergeSiteIds('1284', [7, 9, 5]);
    expect(merged, [9, 7, 5]);
    // Second sync is idempotent.
    expect(await favourites.mergeSiteIds('1284', [7, 5]), [9, 7, 5]);
  });
}
