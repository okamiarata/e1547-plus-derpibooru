import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1446 cold cursor chain is missing, warm chain is not', () {
    // Stored page 1 on a fresh client: no chain at all.
    expect(tumblrCursorChainMissing(const [], 2), isTrue);
    expect(tumblrCursorChainMissing(const [null], 2), isTrue);
    expect(tumblrCursorChainMissing(const ['/next'], 3), isTrue);
    // Warm chain from page 1 in this process.
    expect(tumblrCursorChainMissing(const ['/next'], 2), isFalse);
    expect(tumblrCursorChainMissing(const ['/a', '/b'], 3), isFalse);
    // Page 1 never needs a cursor.
    expect(tumblrCursorChainMissing(const [], 1), isFalse);
  });

  test('§1446 client rebuilds chain instead of ending grid', () {
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(
      client,
      contains('static final Map<String, List<String?>> _tumblrNextHrefs'),
    );
    expect(client, contains('tumblrCursorChainMissing(chain, pageNumber)'));
    expect(client, contains('page: pageNumber - 1'));
    expect(client, contains('chain-rebuilt'));
    expect(client, contains('no-cursor'));
    // Chain keyed per identity, never shared across accounts.
    expect(client, contains(r'${identity.host}|${identity.username}|'));
    // OAuth offset routes keep paging by page number (§1326).
    expect(client, contains('tumblrOAuthOffsetPaginated(route)'));
  });
}
