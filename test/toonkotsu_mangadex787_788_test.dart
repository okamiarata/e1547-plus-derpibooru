import 'dart:io';

import 'package:e1547/post/data/mangadex.dart';
import 'package:e1547/shared/data/custom_hosts.dart';
import 'package:flutter_test/flutter_test.dart';

/// §787 (Okami 2026-12-20 01:14 CST): ToonKotsu session
/// visible but the check stayed opaque. §788 (01:15 CST):
/// MangaDex Home and Hot identical.
void main() {
  group('§787 ToonKotsu session confirm', () {
    test('signed proof wins over a leftover guest label', () {
      expect(
        customHostCaptureSessionReady(
          cookies: const {'tk-session': 'value'},
          pageHtml:
              'Continue reading Your library '
              'Sign in or create an account',
          pageUrl: 'https://toonkotsu.com/',
          webStorage: const {'tk:account': '{"user":"u1","name":"reader"}'},
          host: 'toonkotsu.com',
        ),
        isTrue,
      );
    });

    test('profile button in lights even without storage/cookie', () {
      expect(
        customHostCaptureSessionReady(
          cookies: const {},
          pageHtml:
              'Continue reading Your library '
              'data-profile-button="in"',
          pageUrl: 'https://toonkotsu.com/',
          host: 'toonkotsu.com',
        ),
        isTrue,
      );
    });

    test('account id spellings parse; guest still never lights', () {
      expect(
        toonkotsuAccountFromStorage('{"id":42,"username":"reader"}')?.user,
        '42',
      );
      expect(
        customHostCaptureSessionReady(
          cookies: const {'tk-session': 'guest'},
          pageHtml:
              'Most popular today '
              'data-profile-button="out" '
              'Sign in or create an account',
          pageUrl: 'https://toonkotsu.com/',
          webStorage: const {'tk:account': 'null'},
          host: 'toonkotsu.com',
        ),
        isFalse,
      );
    });

    test('probe script reads data-profile-button', () {
      expect(customHostCaptureProbeScript, contains('data-profile-button'));
      expect(
        File('lib/shared/data/custom_hosts.dart').readAsStringSync(),
        contains('§787'),
      );
    });
  });

  group('§788 MangaDex Home vs Hot', () {
    test('order:rank is followedCount, Home stays latest', () {
      expect(mangaDexSearchQuery('order:rank').order, 'followedCount');
      expect(mangaDexSearchQuery('order:hot').order, 'followedCount');
      expect(mangaDexSearchQuery('').order, 'latestUploadedChapter');
      expect(
        mangaDexSearchQuery('order:rank').order,
        isNot(mangaDexSearchQuery('').order),
      );
    });
  });
}
