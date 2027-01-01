import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1323 enmienda (Okami 2026-12-31 18:54 CST, PC
/// build §1310–§1321): «En itaku si carga home pero
/// hot no» corregido enseguida: «Perdona, si cargo
/// pero tardo mucho». Hot loads — slowness, not a
/// failed/empty Hot. The retained first paint is
/// the §1320 hidden-NSFW await (up to its 45 s cap
/// when Dio Hot serves zero e-rated rows) stacked
/// on the list leg + detail enrichment; a page
/// two-thirds full must paint without fill legs.
void main() {
  test('hot is trending and paints two-thirds full', () {
    final hot = itakuImagesQueryParams(
      itakuSearchQuery('order:rank'),
      pageSize: 30,
    );
    expect(hot['ordering'], '-hotness_score');
    expect(itakuFillSatisfied(collected: 20, perPage: 30), isTrue);
    expect(itakuFillSatisfied(collected: 19, perPage: 30), isFalse);
  });

  test('hidden await only retains paint without dio nsfw', () {
    expect(
      itakuAwaitHiddenNsfw(hiddenStarted: true, dioHasNsfw: true),
      isFalse,
    );
    expect(
      itakuAwaitHiddenNsfw(hiddenStarted: true, dioHasNsfw: false),
      isTrue,
    );
    expect(
      itakuAwaitHiddenNsfw(hiddenStarted: false, dioHasNsfw: false),
      isFalse,
    );
    // §1320 cap unchanged by this amendment: the
    // base §1323 round owns any grace/cache change,
    // reconciled before build.
    expect(itakuNsfwHiddenTimeout, const Duration(seconds: 45));
  });
}
