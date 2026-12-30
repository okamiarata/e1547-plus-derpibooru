import 'dart:io';

import 'package:e1547/post/data/tumblr.dart';
import 'package:e1547/shared/data/website_document.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1185 cookie dedupe first wins, seed matches Dio pair', () {
    final headers = {'Cookie': 'sid=fresh; other=1; sid=stale'};
    expect(tumblrSessionCookie(headers), 'sid=fresh; other=1');
    expect(hiddenSeedCookies(headers)['sid'], 'fresh');
  });

  test('§1185 feed fetcher is seeded', () {
    final src = File('lib/post/data/client.dart').readAsStringSync();
    final i = src.indexOf('§1185');
    expect(i, greaterThan(0));
    expect(src.substring(i, i + 1400), contains('seedCookies: seed'));
    // Log amendment: capture ready, cookie jar empty —
    // Web Storage seeds too, counts only in log.
    expect(
      src.substring(i, i + 1400),
      contains('seedWebStorage: storage'),
    );
    final user = File('lib/user/data/client.dart').readAsStringSync();
    expect(user, contains('_isTumblr'));
  });
}
