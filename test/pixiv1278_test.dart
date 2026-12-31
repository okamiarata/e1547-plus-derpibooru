import 'dart:io';

import 'package:e1547/shared/data/pixiv.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1278 Pixiv like bot check PC', () {
    test('hidden seed is session-only, no transport/family cookies', () {
      final Map<String, String> seed = pixivHiddenSeedCookies({
        'Cookie':
            'PHPSESSID=4242_token; cf_clearance=accounts-minted; '
            '__cf_bm=stale; FANBOXSESSID=family; plaza_session=booth',
      });
      expect(seed, {'PHPSESSID': '4242_token'});
    });

    test('guest or missing session seeds nothing', () {
      expect(pixivHiddenSeedCookies(null), isEmpty);
      expect(
        pixivHiddenSeedCookies({'Cookie': 'PHPSESSID=guestmint'}),
        isEmpty,
      );
      expect(
        pixivHiddenSeedCookies({'Cookie': 'cf_clearance=only'}),
        isEmpty,
      );
    });

    test('encoded separator normalized like stored session', () {
      expect(
        pixivHiddenSeedCookies({'Cookie': 'PHPSESSID=4242%5Ftoken'}),
        {'PHPSESSID': '4242_token'},
      );
    });

    test('hidden like uses session-only seed and XHR shape', () {
      final String client = File(
        'lib/post/data/client.dart',
      ).readAsStringSync();
      final int start = client.indexOf('_pixivBookmarkHidden(');
      final String like = client.substring(
        start,
        client.indexOf('_pixivSetBookmarkDio(', start),
      );
      // §1300: attempts helper, session-only first.
      expect(like, contains('pixivHiddenSeedAttempts('));
      expect(like, isNot(contains('hiddenSeedCookies(identity.headers)')));
      expect(like, contains("'x-requested-with': 'XMLHttpRequest'"));
      // Storage seeding §1206 stays.
      expect(like, contains('seedWebStorage: storage'));
    });
  });
}
