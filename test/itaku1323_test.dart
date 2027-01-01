import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1323 (Okami 2026-12-31 18:54 CST, PC build
/// §1310–§1321): «En itaku si carga home pero hot no».
/// Shipped Hot ordered `-num_likes` over all time, the
/// leg that 429'd/timed out (§1270) while Home Newest
/// loaded. Site Trending pairs `-hotness_score` with
/// `date_range=3_days`; Hot sends both.
void main() {
  test('hot is trending window, home newest all time', () {
    final home = itakuImagesQueryParams(itakuSearchQuery(''), pageSize: 30);
    final hot = itakuImagesQueryParams(
      itakuSearchQuery('order:rank'),
      pageSize: 30,
    );
    expect(home['ordering'], '-date_added');
    expect(home['date_range'], '');
    expect(hot['ordering'], '-hotness_score');
    expect(hot['date_range'], '3_days');
    expect(
      hot['maturity_rating'],
      containsAll(<String>['SFW', 'Questionable', 'NSFW']),
    );
    // Aliases same window; most-liked stays all time.
    expect(itakuSearchQuery('order:hot').dateRange, '3_days');
    expect(itakuSearchQuery('order:trending').dateRange, '3_days');
    expect(itakuSearchQuery('order:score').dateRange, '');
    // Window survives maturity narrowing (NSFW switch)
    // and the Reading text leg.
    expect(
      itakuSearchQuery(
        'order:rank',
      ).withMaturityRatings(const ['SFW']).dateRange,
      '3_days',
    );
    expect(
      itakuPostsQueryParams(
        itakuSearchQuery('order:rank type:reading'),
        pageSize: 30,
      )['date_range'],
      '3_days',
    );
    // Favorites leg never inherits the window.
    expect(
      itakuImagesQueryParams(
        itakuSearchQuery('order:rank'),
        pageSize: 30,
        starsOf: 1,
      )['date_range'],
      '',
    );
  });

  test('stored failed hot pages cannot pose as trending', () {
    final String query = File(
      'lib/post/data/query.dart',
    ).readAsStringSync();
    expect(query, contains("'itaku-feed-1323'"));
    expect(query, isNot(contains("'itaku-feed-1322'")));
  });
}
