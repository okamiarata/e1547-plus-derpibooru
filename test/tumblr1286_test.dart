import 'dart:io';

import 'package:e1547/post/data/tumblr.dart';
import 'package:flutter_test/flutter_test.dart';

// §1286 (Okami 2026-12-31 11:03 CST, PC build
// §1276–§1285: «tumblr aun no carga», skeleton):
// §1285 stripped cf_clearance from the hidden
// seed; a headless window that cannot solve a
// fresh challenge burns readiness + fetcher in
// skeleton. Session-only first, full-jar retry
// only on failure; Dio leg bounded; like leg
// swept to session-only.
void main() {
  test('§1286 seed attempts stripped then full', () {
    final attempts = tumblrHiddenSeedAttempts(const {
      'cookie': 'cf_clearance=old; __cf_bm=old; pfp=sess',
    });
    expect(attempts.length, 2);
    expect(attempts.first, {'pfp': 'sess'});
    expect(attempts.last['cf_clearance'], 'old');
    expect(attempts.last['pfp'], 'sess');
  });

  test('§1286 no transport cookie, one attempt', () {
    final attempts = tumblrHiddenSeedAttempts(const {'cookie': 'pfp=sess'});
    expect(attempts.length, 1);
    expect(attempts.first, {'pfp': 'sess'});
    expect(tumblrHiddenSeedAttempts(null).length, 1);
  });

  test('§1286 client retries attempts, bounds dio', () {
    final src = File('lib/post/data/client.dart').readAsStringSync();
    final i = src.indexOf('§1286: session-only seed first');
    expect(i, greaterThan(0));
    final block = src.substring(i, i + 4000);
    expect(block, contains('tumblrHiddenSeedAttempts'));
    expect(block, contains(r'attempt=$attempt'));
    expect(block, contains('seedCookies: attempts.last'));
    expect(src, contains('§1286: bound the Dio leg'));
    expect(src, contains('§1286 sweep: like seeds session-only'));
  });
}
