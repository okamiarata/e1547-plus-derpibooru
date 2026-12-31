import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1267 session-only seed keeps session, drops clearance', () {
    final seed = philomenaWriteSessionOnlySeed({
      '_philomena_key': 'a',
      'user_remember_me': 'b',
      'cf_clearance': 'c',
      'techaro.lol-anubis-auth': 'd',
    });
    expect(seed.keys, containsAll(['_philomena_key', 'user_remember_me']));
    expect(seed.length, 2);
  });

  test('§1267 retry only on 401/403/419 with clearance seeded', () {
    final withClearance = {'_philomena_key': 'a', 'cf_clearance': 'c'};
    expect(philomenaWriteRetrySessionOnly('status:403', withClearance), isTrue);
    expect(philomenaWriteRetrySessionOnly('status:401', withClearance), isTrue);
    expect(philomenaWriteRetrySessionOnly('status:419', withClearance), isTrue);
    // Tantabus success / guest honesty never retry this pass.
    expect(philomenaWriteRetrySessionOnly('status:200', withClearance), isFalse);
    expect(philomenaWriteRetrySessionOnly('guest', withClearance), isFalse);
    // Session-only jar already: no different pass to make.
    expect(
      philomenaWriteRetrySessionOnly('status:403', {'_philomena_key': 'a'}),
      isFalse,
    );
    // No session cookie: never invent one.
    expect(
      philomenaWriteRetrySessionOnly('status:403', {'cf_clearance': 'c'}),
      isFalse,
    );
  });

  test('§1267 both executors wired, mobile seeded §1266 intact', () {
    for (final path in [
      'lib/post/data/philomena_web.dart',
      'lib/post/data/philomena_desktop.dart',
    ]) {
      final src = File(path).readAsStringSync();
      expect(src, contains('philomenaWriteRetrySessionOnly(result, seedCookies)'));
      expect(src, contains('hidden-retry-session-only'));
    }
    final web = File('lib/post/data/philomena_web.dart').readAsStringSync();
    expect(web, contains('seedCookies: seed'));
  });
}
