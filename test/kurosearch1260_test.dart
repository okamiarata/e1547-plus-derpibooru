import 'package:e1547/post/data/rule34.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1260 (Okami 2026-12-30 19:35 CST): Kurosearch
/// Favorites only showed new app likes, not old ones.
/// Local list first, then account fav:<id> fills page.
void main() {
  test('§1260 one new local like fills from account list', () {
    final plan = kurosearchFavouritePagePlan([9], page: 1, perPage: 30);
    expect(plan.localSlice, [9]);
    expect(plan.fill, 29);
    expect(plan.apiStart, 0);
  });

  test('§1260 page two continues account list, no repeat', () {
    final plan = kurosearchFavouritePagePlan([9], page: 2, perPage: 30);
    expect(plan.localSlice, isEmpty);
    expect(plan.fill, 30);
    // Merged offset 30 minus 1 local = account index 29.
    expect(plan.apiStart, 29);
  });

  test('§1260 many local likes paginate before account', () {
    final ids = List.generate(65, (i) => i);
    final p2 = kurosearchFavouritePagePlan(ids, page: 2, perPage: 30);
    expect(p2.localSlice.length, 30);
    expect(p2.fill, 0);
    final p3 = kurosearchFavouritePagePlan(ids, page: 3, perPage: 30);
    expect(p3.localSlice.length, 5);
    expect(p3.fill, 25);
    expect(p3.apiStart, 0);
  });
}
