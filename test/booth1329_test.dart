import 'dart:io';

import 'package:e1547/post/data/booth.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1329 BOOTH plaza suffix jar hygiene', () {
    // Okami 2026-12-31 19:13 CST, PC build §1310–§1321:
    // Pixiv likes work, BOOTH like/Favorites still 401.
    // Exact-name family sets survived §1303: Pixiv
    // rotation persist dropped a differently-suffixed
    // plaza, and reconnect left the guest variant beside
    // the signed one.
    test('header sends only the last-saved plaza variant', () {
      final String? header = pixivFamilyCookieHeader(const {
        'Cookie':
            '_plaza_session_guest=g; PHPSESSID=1_x; '
            '_plaza_session_signed=s; adult=t',
      }, 'booth.pm');
      expect(header, contains('_plaza_session_signed=s'));
      expect(header, isNot(contains('_plaza_session_guest')));
      expect(header, isNot(contains('PHPSESSID')));
    });

    test('seed plants only the last-saved plaza variant', () {
      final seed = pixivFamilySeedCookies(const {
        '_plaza_session_guest': 'g',
        '_plaza_session_signed': 's',
        'PHPSESSID': '1_x',
      });
      expect(
        seed.where((s) => s.name.startsWith('_plaza_session')).single.name,
        '_plaza_session_signed',
      );
    });

    test('capture replaces stored cookie of same service', () {
      expect(
        pixivFamilyCaptureReplacesStoredCookie('_plaza_session_guest', [
          '_plaza_session_signed',
        ]),
        isTrue,
      );
      expect(
        pixivFamilyCaptureReplacesStoredCookie('_plaza_session_guest', [
          'PHPSESSID',
        ]),
        isFalse,
      );
      expect(
        pixivFamilyCaptureReplacesStoredCookie('FANBOXSESSID', [
          '_plaza_session_signed',
        ]),
        isFalse,
      );
      expect(isPixivFamilySessionCookieName('_plaza_session_any'), isTrue);
    });

    test('exact-name family sets swept to the predicate', () {
      final String dio = File('lib/client/data/dio.dart').readAsStringSync();
      expect(dio, contains('isPixivFamilySessionCookieName(name)'));
      expect(
        dio,
        isNot(contains('!pixivFamilySessionCookieNames.contains(name)')),
      );
      final String desktop = File(
        'lib/identity/widget/desktop_session.dart',
      ).readAsStringSync();
      expect(desktop, contains('pixivFamilyCaptureReplacesStoredCookie'));
      final String mobile = File(
        'lib/account/widget/cookie.dart',
      ).readAsStringSync();
      expect(mobile, contains('pixivFamilyCaptureReplacesStoredCookie'));
    });

    test('wish script reports page sign-in proof', () {
      final String script = boothWishHiddenScript(42);
      expect(script, contains('signed:signed'));
      expect(script, contains('wish_lists|library|following'));
      final failed = boothWishHiddenOutcome(
        '{"outcome":"failed","status":401,"signed":false}',
      );
      expect(failed.status, 401);
      expect(failed.signed, isFalse);
      final signed = boothWishHiddenOutcome(
        '{"outcome":"ok","status":200,"signed":true,'
        '"count":3,"wished":true}',
      );
      expect(signed.wished, isTrue);
      expect(signed.signed, isTrue);
    });
  });
}
