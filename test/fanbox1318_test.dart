import 'dart:io';

import 'package:e1547/shared/data/pixiv.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1318 FANBOX seeded=0 storage=0 PC', () {
    test('merged headers carry saved web storage', () {
      final merged = mergedFanboxSessionHeaders([
        (
          host: 'https://www.pixiv.net',
          headers: {
            'Cookie': 'PHPSESSID=4242_token',
            'x-fluffyhoof-web-storage-session': '{"k":"pixiv"}',
          },
        ),
        (
          host: 'https://www.fanbox.cc',
          headers: {
            'Cookie': 'FANBOXSESSID=fanbox-session',
            'x-fluffyhoof-web-storage-session': '{"k":"fanbox"}',
          },
        ),
      ]);
      expect(merged?['Cookie'], contains('FANBOXSESSID=fanbox-session'));
      // FANBOX identity wins storage, like its cookie.
      expect(
        merged?['x-fluffyhoof-web-storage-session'],
        '{"k":"fanbox"}',
      );
    });

    test('no storage anywhere stays absent, cookie still merges', () {
      final merged = mergedFanboxSessionHeaders([
        (
          host: 'https://www.pixiv.net',
          headers: {'Cookie': 'PHPSESSID=4242_token; FANBOXSESSID=f'},
        ),
      ]);
      expect(merged?['Cookie'], contains('FANBOXSESSID=f'));
      expect(
        merged?.containsKey('x-fluffyhoof-web-storage-session'),
        isFalse,
      );
    });

    test('hidden leg logs outcome beside seeded/storage', () {
      final String feed = File(
        'lib/studio/data/fanbox_feed.dart',
      ).readAsStringSync();
      expect(feed, contains("outcome=\${payload == null ? 'unusable' : 'ok'}"));
      expect(feed, contains('outcome=error'));
    });
  });
}
