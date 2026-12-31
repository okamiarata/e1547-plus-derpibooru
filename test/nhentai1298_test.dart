import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1298 favorites attempts strip transport first', () {
    final attempts = nhentaiFavoritesSeedAttempts({
      'cookie': 'sessionid=abc; cf_clearance=xyz; csrftoken=t',
    });
    expect(attempts, hasLength(2));
    expect(attempts.first.containsKey('cf_clearance'), isFalse);
    expect(attempts.first['sessionid'], 'abc');
    expect(attempts.last.containsKey('cf_clearance'), isTrue);
    final clean = nhentaiFavoritesSeedAttempts({'cookie': 'sessionid=abc'});
    expect(clean, hasLength(1));
  });

  test('§1298 bounds and siblings without transport', () {
    final source = File('lib/post/data/nhentai.dart').readAsStringSync();
    expect(source, contains('nhentaiFavoritesSeedAttempts(sessionHeaders)'));
    expect(source, contains('.timeout(const Duration(seconds: 12))'));
    expect(source, contains('attempt=\$attempt seeded='));
    expect(
      'hiddenSeedCookiesWithoutTransport'.allMatches(source).length,
      greaterThanOrEqualTo(2), // §1308 like leg via attempts helper
    );
    expect(source, contains("nhentaiFavoritesPagePath = '/user/favorites'"));
  });
}
