import 'dart:io';

import 'package:e1547/shared/data/pixiv.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1279 FANBOX New/Follows PC', () {
    test('hidden seed is FANBOXSESSID only, no family/transport', () {
      expect(
        fanboxHiddenSeedCookies({
          'Cookie':
              'PHPSESSID=4242_token; cf_clearance=accounts-minted; '
              'FANBOXSESSID=fanbox-session; _plaza_session_nktz7u=booth',
        }),
        {'FANBOXSESSID': 'fanbox-session'},
      );
    });

    test('guest or missing FANBOX session seeds nothing', () {
      expect(fanboxHiddenSeedCookies(null), isEmpty);
      expect(
        fanboxHiddenSeedCookies({'Cookie': 'PHPSESSID=4242_token'}),
        isEmpty,
      );
      expect(
        fanboxHiddenSeedCookies({'Cookie': 'FANBOXSESSID='}),
        isEmpty,
      );
    });

    test('signed reads seed hidden leg, writes session-only', () {
      final String feed = File(
        'lib/studio/data/fanbox_feed.dart',
      ).readAsStringSync();
      final int start = feed.indexOf('_fanboxWebViewJson(');
      final String hidden = feed.substring(
        start,
        feed.indexOf('fanboxJsonFromDocument', start),
      );
      expect(hidden, contains('fanboxHiddenSeedCookies(headers)'));
      expect(hidden, contains('seedCookies: seed'));
      expect(hidden, contains('seedWebStorage: storage'));
      expect(hidden, contains('FanboxFeed leg=hidden'));
      // Every call site passes the saved headers.
      expect(
        RegExp(r'_fanboxWebViewJson\([^)]*\)', dotAll: true)
            .allMatches(feed)
            .where((m) => !m.group(0)!.contains('Future'))
            .every((m) => m.group(0)!.contains('headers')),
        isTrue,
      );
      // Write leg no longer seeds the whole family jar.
      expect(feed, isNot(contains('hiddenSeedCookies(headers)')));
      expect(
        feed,
        contains('seedCookies: fanboxHiddenSeedCookies(headers)'),
      );
    });
  });
}
