import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1322 (Okami 2026-12-31 18:51 CST, PC build
/// §1310–§1321): «home y hot en itaku son iguales, en
/// vez de ser newest en home y trending en hot».
/// §1255 guessed `-num_likes` for Trending; the
/// galleries/images endpoint does not honor it and
/// served its `-date_added` default, so Hot repeated
/// Home. The site's trending ordering is
/// `-hotness_score`.
void main() {
  test('home newest, hot trending, distinct orderings', () {
    final home = itakuImagesQueryParams(itakuSearchQuery(''), pageSize: 30);
    final hot = itakuImagesQueryParams(
      itakuSearchQuery('order:rank'),
      pageSize: 30,
    );
    expect(home['ordering'], '-date_added');
    expect(hot['ordering'], '-hotness_score');
    expect(hot['ordering'], isNot(home['ordering']));
    // Same Images section shape otherwise: maturity
    // incl. NSFW, no is_video filter on All chip.
    expect(
      hot['maturity_rating'],
      containsAll(<String>['SFW', 'Questionable', 'NSFW']),
    );
    expect(hot.containsKey('is_video'), isFalse);
    // Aliases land on trending; most-liked stays likes.
    expect(itakuSearchQuery('order:hot').ordering, '-hotness_score');
    expect(itakuSearchQuery('order:trending').ordering, '-hotness_score');
    expect(itakuSearchQuery('order:score').ordering, '-num_likes');
    expect(itakuSearchQuery('order:likes').ordering, '-num_likes');
  });

  test('stored newest-as-hot pages cannot pose as trending', () {
    final String query = File(
      'lib/post/data/query.dart',
    ).readAsStringSync();
    expect(query, contains("'itaku-feed-1323'"));
    expect(query, isNot(contains("'itaku-feed-1301'")));
  });
}
