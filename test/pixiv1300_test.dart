import 'dart:io';

import 'package:e1547/shared/data/pixiv.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1300 Pixiv like bot check PC', () {
    test('attempts: session-only, then session+transport, no family', () {
      final List<Map<String, String>> attempts = pixivHiddenSeedAttempts({
        'Cookie':
            'PHPSESSID=4242_token; cf_clearance=stored; '
            '__cf_bm=bm; FANBOXSESSID=family; plaza_session=booth',
      });
      expect(attempts, [
        {'PHPSESSID': '4242_token'},
        {'PHPSESSID': '4242_token', 'cf_clearance': 'stored', '__cf_bm': 'bm'},
      ]);
    });

    test('no transport stored: single session-only attempt', () {
      expect(
        pixivHiddenSeedAttempts({'Cookie': 'PHPSESSID=4242_token'}),
        [
          {'PHPSESSID': '4242_token'},
        ],
      );
    });

    test('guest seeds nothing, no invented attempt', () {
      expect(pixivHiddenSeedAttempts(null), [{}]);
      expect(
        pixivHiddenSeedAttempts({'Cookie': 'cf_clearance=only'}),
        [{}],
      );
    });

    test('hidden like loops attempts, logs attempt, storage stays', () {
      final String client = File(
        'lib/post/data/client.dart',
      ).readAsStringSync();
      final int start = client.indexOf('_pixivBookmarkHidden(');
      final String like = client.substring(
        start,
        client.indexOf('_pixivSetBookmarkDio(', start),
      );
      expect(like, contains('pixivHiddenSeedAttempts('));
      expect(like, contains("'attempt': attempt"));
      expect(like, contains('seedWebStorage: storage'));
      expect(like, isNot(contains('hiddenSeedCookies(identity.headers)')));
    });
  });
}
