import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// §1371: Tailspace FollowSync failed with
/// `Unsupported operation: Pools are not available on
/// Tailspace.` — a pool: follow without title asked
/// PoolClient.get for title decoration and the
/// UnsupportedError killed the whole sync.
void main() {
  test('§1371 unsupported pool title never kills sync', () {
    final String sync = File('lib/follow/data/sync.dart').readAsStringSync();
    expect(sync, contains('on UnsupportedError'));
    expect(sync, contains('Pool title skipped for {tags}: unsupported host'));
    // Posts refresh before the optional pool title.
    expect(
      sync.indexOf('follow = follow.withUnseen'),
      lessThan(sync.indexOf('on UnsupportedError')),
    );
  });

  test('§1371 pool-less hosts still throw honestly in client', () {
    final String client = File('lib/pool/data/client.dart').readAsStringSync();
    expect(client, contains('Pools are not available on Tailspace.'));
    expect(client, contains('Pools are not available on FurAffinity.'));
  });
}
