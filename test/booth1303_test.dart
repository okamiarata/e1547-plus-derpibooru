import 'dart:io';

import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1303 BOOTH session is its own, never Pixiv proof', () {
    Identity identity(String host, Map<String, String>? headers) =>
        Identity(id: 1, host: host, username: 'tester', headers: headers);

    test('stored proof per family service', () {
      const Map<String, String> pixivOnly = {'Cookie': 'PHPSESSID=123_token'};
      // Log 2026-12-31 13:11 CST: banner/stored=present
      // from PHPSESSID while hidden seeded=0 (no plaza).
      expect(
        hasStoredWebsiteSession(identity('https://booth.pm', pixivOnly)),
        isFalse,
      );
      expect(
        hasStoredWebsiteSession(identity('https://www.fanbox.cc', pixivOnly)),
        isFalse,
      );
      expect(
        hasStoredWebsiteSession(identity('https://www.pixiv.net', pixivOnly)),
        isTrue,
      );
      expect(
        hasStoredWebsiteSession(
          identity('https://booth.pm', const {
            'Cookie': '_plaza_session_nktz7u=booth',
          }),
        ),
        isTrue,
      );
      expect(
        hasStoredWebsiteSession(
          identity('https://www.fanbox.cc', const {
            'Cookie': 'FANBOXSESSID=fanbox',
          }),
        ),
        isTrue,
      );
    });

    test('desktop save replaces only captured session cookies', () {
      final String desktop = File(
        'lib/identity/widget/desktop_session.dart',
      ).readAsStringSync();
      // §137 own-service rule: a Pixiv capture without
      // the plaza/FANBOX cookies must not wipe them.
      expect(desktop, contains("(cookies[name] ?? '').isNotEmpty"));
      expect(desktop, contains('isBoothSessionCookieName(entry.key)'));
      expect(desktop, contains("cookies['FANBOXSESSID']"));
    });

    test('plaza suffix variant travels, seeds and proves', () {
      const Map<String, String> headers = {
        'Cookie': 'PHPSESSID=123_token; _plaza_session_other=signed; adult=t',
      };
      expect(isBoothSessionCookieName('_plaza_session_other'), isTrue);
      expect(hasPixivFamilySession(headers, 'booth.pm'), isTrue);
      expect(
        pixivFamilyCookieHeader(headers, 'accounts.booth.pm'),
        contains('_plaza_session_other=signed'),
      );
      expect(
        pixivFamilyCookieHeader(headers, 'www.pixiv.net'),
        isNot(contains('_plaza_session')),
      );
      expect(boothSeedCookies(headers).keys, contains('_plaza_session_other'));
      expect(
        pixivFamilyServiceCaptureReady(
          service: 'booth',
          cookies: const {'_plaza_session_other': 'signed'},
          pageHtml: 'https://accounts.booth.pm/wish_lists Sign out',
          pageUrl: 'https://booth.pm/en/',
        ),
        isTrue,
      );
      expect(pixivFamilyCaptureUrls, contains('https://accounts.booth.pm'));
    });
  });
}
