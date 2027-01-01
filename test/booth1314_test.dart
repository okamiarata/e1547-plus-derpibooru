import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1314 BOOTH saved session seeds once, parent domain', () {
    test('plaza seeds once on .booth.pm, never per subdomain', () {
      // Okami 2026-12-31 15:19 CST, PC build §1300–§1309:
      // sign-in window guest despite saved session. Seed
      // planted plaza on booth.pm AND accounts.booth.pm
      // beside the persistent jar's guest parent mint.
      final seed = pixivFamilySeedCookies(const {
        'PHPSESSID': '123_token',
        'FANBOXSESSID': 'fanbox',
        '_plaza_session_other': 'signed',
        'adult': 't',
        'cf_clearance': 'transport',
      });
      expect(seed.where((s) => s.name.startsWith('_plaza_session')), [
        (name: '_plaza_session_other', value: 'signed', domain: '.booth.pm'),
      ]);
      expect(seed.where((s) => s.name == 'adult').single.domain, '.booth.pm');
      expect(
        seed.where((s) => s.name == 'PHPSESSID').single.domain,
        '.pixiv.net',
      );
      expect(
        seed.where((s) => s.name == 'FANBOXSESSID').single.domain,
        '.fanbox.cc',
      );
      expect(seed.map((s) => s.name), isNot(contains('cf_clearance')));
      // One entry per cookie name: no duplicates compete.
      expect(seed.map((s) => s.name).toSet().length, seed.length);
    });

    test('desktop and mobile capture seed through the helper', () {
      final String desktop = File(
        'lib/identity/widget/desktop_session.dart',
      ).readAsStringSync();
      final String mobile = File(
        'lib/account/widget/cookie.dart',
      ).readAsStringSync();
      expect(desktop, contains('pixivFamilySeedCookies(stored)'));
      expect(mobile, contains('pixivFamilySeedCookies(stored)'));
    });
  });
}
