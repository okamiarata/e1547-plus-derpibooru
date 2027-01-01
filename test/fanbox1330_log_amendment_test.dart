import 'package:e1547/shared/data/pixiv.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1330 log amendment FANBOX seeded=0', () {
    test('duplicate Cookie/cookie keys: FANBOXSESSID in either seeds', () {
      // §1329 canonical merge: stale jar under one casing must not
      // shadow the FANBOX session saved under the other.
      final merged = mergedFanboxSessionHeaders([
        (
          host: 'https://www.fanbox.cc',
          headers: {
            'Cookie': 'PHPSESSID=4242_token',
            'cookie': 'FANBOXSESSID=fanbox-session',
          },
        ),
      ]);
      expect(fanboxHiddenSeedCookies(merged), {
        'FANBOXSESSID': 'fanbox-session',
      });
    });

    test('jar without FANBOXSESSID seeds nothing (log seeded=0)', () {
      final merged = mergedFanboxSessionHeaders([
        (
          host: 'https://www.fanbox.cc',
          headers: {'Cookie': 'PHPSESSID=4242_token'},
        ),
      ]);
      expect(fanboxHiddenSeedCookies(merged), isEmpty);
    });
  });
}
