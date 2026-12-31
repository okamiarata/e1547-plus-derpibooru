import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1299 seed attempts strip transport first', () {
    final attempts = tmoHentaiSeedAttempts({
      'cookie': 'laravel_session=abc; cf_clearance=xyz; __cf_bm=q',
    });
    expect(attempts, hasLength(2));
    expect(attempts.first.containsKey('cf_clearance'), isFalse);
    expect(attempts.first.containsKey('__cf_bm'), isFalse);
    expect(attempts.first['laravel_session'], 'abc');
    expect(attempts.last.containsKey('cf_clearance'), isTrue);
    final clean = tmoHentaiSeedAttempts({'cookie': 'laravel_session=abc'});
    expect(clean, hasLength(1));
    expect(tmoHentaiSeedAttempts(null).single, isEmpty);
  });

  test('§1299 every hidden leg swept, like never re-posts unconfirmed', () {
    final source = File('lib/post/data/tmohentai.dart').readAsStringSync();
    // Only the full-jar half of the attempts helper
    // may seed the whole saved jar.
    expect('hiddenSeedCookies('.allMatches(source).length, 1);
    expect(source, contains('tmoHentaiSeedAttempts(sessionHeaders)'));
    expect(source, contains("tmoHentaiSeedAttempts({'cookie': ?cookie})"));
    expect(source, contains('attempt=\$attempt seeded='));
    // Answered-but-unconfirmed toggle still throws
    // instead of toggling again on a guess.
    expect(source, contains('never toggle'));
    expect(source, contains('sendTimeout: const Duration(seconds: 15)'));
  });
}
