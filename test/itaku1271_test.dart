import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1271 (Okami 2026-12-31 08:44 CST, PC build
/// §1251–§1265): «Revise itaku, la feed de home y hot
/// no se actualiza». Stored pages revalidated by
/// refetching every loaded page, the burst tripped
/// the 429, and the failed refetch kept painting the
/// stored feed. Refresh keeps the fresh first page
/// only, under a bumped key.
void main() {
  test('refetch truncates to the fresh first page', () {
    final InfiniteQueryData<List<int>, int> cached =
        InfiniteQueryData<List<int>, int>(
          pages: [
            [1, 2],
            [3, 4],
            [5, 6],
          ],
          args: [1, 2, 3],
        );
    final InfiniteQueryData<List<int>, int> current =
        InfiniteQueryData<List<int>, int>(
          pages: [
            [9, 8],
          ],
          args: [1],
        );
    expect(itakuFirstPageOnlyRefetch([9, 8], current, cached), current);
    // A later page never truncates mid-refetch.
    final InfiniteQueryData<List<int>, int> twoPages =
        InfiniteQueryData<List<int>, int>(
          pages: [
            [9, 8],
            [7, 6],
          ],
          args: [1, 2],
        );
    expect(itakuFirstPageOnlyRefetch([7, 6], twoPages, cached), isNull);
  });

  test('Itaku paged queries wire first-page refresh, bumped key', () {
    final String query = File(
      'lib/post/data/query.dart',
    ).readAsStringSync();
    expect(query, contains("'itaku-feed-1323'")); // §1322 bump
    expect(query, isNot(contains('itaku-newest-1192')));
    expect(
      'onPageRefetched: itakuNewest ? itakuFirstPageOnlyRefetch : null'
          .allMatches(query)
          .length,
      1,
    );
    expect(query, contains('isItakuHost(identity.host)'));
    // Home/Hot ordering contract §1255, trending value §1322.
    final String itaku = File(
      'lib/post/data/itaku.dart',
    ).readAsStringSync();
    expect(itaku, contains("ordering = '-date_added'"));
    expect(itaku, contains("'rank'"));
    expect(itaku, contains("'-hotness_score'"));
  });
}
