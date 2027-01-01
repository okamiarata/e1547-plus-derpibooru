import 'dart:io';

import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1314 log amendment BOOTH stored=absent seeded=false', () {
    // Okami 2026-12-31 15:21 CST, PC build §1300–§1309:
    // SessionDetect booth.pm ready with plaza cookie in
    // page, stored=absent seeded=false; Favorites hidden
    // seeded=0 401 right after. No plaza was stored, so
    // seed-once alone could not show the saved session.
    Identity identity(String host, String cookie) =>
        Identity(id: 1, host: host, username: 'tester', headers: {
          'Cookie': cookie,
        });

    test('family jar seeds even when own cookie absent', () {
      final Identity booth = identity(
        'https://booth.pm',
        'PHPSESSID=123_token; FANBOXSESSID=fanbox',
      );
      // Banner/stored= still own-cookie honest.
      expect(hasStoredWebsiteSession(booth), isFalse);
      // But capture seeding plants the family jar, so the
      // Pixiv SSO behind BOOTH sign-in sees the account.
      final Map<String, String> stored = storedWebsiteSessionCookies(booth);
      expect(stored.keys, containsAll(['PHPSESSID', 'FANBOXSESSID']));
      final seeds = pixivFamilySeedCookies(stored);
      expect(seeds.map((s) => s.name), containsAll(['PHPSESSID', 'FANBOXSESSID']));
      expect(seeds.where((s) => s.name.startsWith('_plaza')), isEmpty);
    });

    test('empty family jar still seeds nothing', () {
      expect(
        storedWebsiteSessionCookies(
          identity('https://booth.pm', 'adult=t; cf_clearance=x'),
        ),
        isEmpty,
      );
    });

    test('desktop save checks verdict and logs SessionSave leg', () {
      final String desktop = File(
        'lib/identity/widget/desktop_session.dart',
      ).readAsStringSync();
      expect(desktop, contains('final bool saved = await widget.saveSession'));
      expect(desktop, contains('SessionSave leg'));
      expect(desktop, contains('Nothing was saved'));
    });
  });
}
