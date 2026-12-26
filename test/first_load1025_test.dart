import 'dart:io';

import 'package:e1547/post/data/query.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1025 empty first page retries once and loads', () async {
    int calls = 0;
    final List<int> ids = await retryEmptyFirstPostPage(
      1,
      () async => ++calls == 1 ? const [] : const [7, 8],
      delay: Duration.zero,
    );
    expect(ids, [7, 8]);
    expect(calls, 2);
  });

  test('§1025 still empty is honest empty, no loop', () async {
    int calls = 0;
    final List<int> ids = await retryEmptyFirstPostPage(1, () async {
      calls++;
      return const [];
    }, delay: Duration.zero);
    expect(ids, isEmpty);
    expect(calls, 2);
  });

  test('§1025 non-empty and later pages never retry', () async {
    int calls = 0;
    expect(
      await retryEmptyFirstPostPage(1, () async {
        calls++;
        return const [1];
      }, delay: Duration.zero),
      [1],
    );
    expect(
      await retryEmptyFirstPostPage(2, () async {
        calls++;
        return const [];
      }, delay: Duration.zero),
      isEmpty,
    );
    expect(calls, 2);
  });

  test('§1025 shared by sibling post lists', () {
    final String src = File('lib/post/data/query.dart').readAsStringSync();
    // _usePage, FA watched, favorites, byParent, timeline, byTags.
    expect(
      'queryFn: (page) => retryEmptyFirstPostPage('.allMatches(src).length,
      6,
    );
  });
}
