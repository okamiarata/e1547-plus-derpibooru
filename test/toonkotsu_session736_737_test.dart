import 'dart:io';

import 'package:e1547/post/data/toonkotsu.dart';
import 'package:e1547/shared/data/custom_hosts.dart';
import 'package:flutter_test/flutter_test.dart';

/// §736/§737 (Okami 2026-12-19 20:34 CST): ToonKotsu
/// signed in but the check stayed opaque, and guest
/// browsing died on the bot check.
void main() {
  String read(String path) => File(path).readAsStringSync();

  const String signedInPage =
      'Continue reading 4 Your library 5 reader334300 '
      '<button aria-label="reader334300: your profile '
      'and account" data-profile-button="in"></button>';
  const String guestPage =
      'Most popular today '
      '<button aria-label="Sign in or create an account" '
      'data-profile-button="out"></button> Sign in '
      'Create an account';

  group('§736 ToonKotsu session detection', () {
    test('signed in: tk:account + tk-session lights', () {
      expect(
        customHostCaptureSessionReady(
          cookies: const {'tk-session': 'value'},
          pageHtml: signedInPage,
          pageUrl: 'https://toonkotsu.com/',
          webStorage: const {
            'tk:account': '{"user":"u1","name":"reader334300"}',
          },
          host: 'toonkotsu.com',
        ),
        isTrue,
      );
    });

    test('signed in: account + profile marker, no cookie', () {
      expect(
        customHostCaptureSessionReady(
          cookies: const {},
          pageHtml: signedInPage,
          pageUrl: 'https://toonkotsu.com/',
          webStorage: const {
            'tk:account': '{"user":"u1","name":"reader334300"}',
          },
          host: 'toonkotsu.com',
        ),
        isTrue,
      );
    });

    test('guest never lights (§728 intact)', () {
      expect(
        customHostCaptureSessionReady(
          cookies: const {'tk-session': 'guest-value'},
          pageHtml: guestPage,
          pageUrl: 'https://toonkotsu.com/',
          webStorage: const {'tk:account': 'null'},
          host: 'toonkotsu.com',
        ),
        isFalse,
      );
      expect(
        customHostCaptureSessionReady(
          cookies: const {},
          pageHtml: 'Continue reading Your library',
          pageUrl: 'https://toonkotsu.com/',
          host: 'toonkotsu.com',
        ),
        isFalse,
      );
    });

    test('saved account counts as stored session', () {
      final String? encoded = encodeCustomHostWebStorageSession(const {
        'tk:account': '{"user":"u1","name":"reader334300"}',
      });
      expect(encoded, isNotNull);
      expect(
        hasCustomHostSession({customHostWebStorageSessionHeader: encoded!}),
        isTrue,
      );
      expect(
        encodeCustomHostWebStorageSession(const {'tk:account': 'null'}),
        isNull,
      );
    });

    test('capture lists include ToonKotsu (mobile+desktop)', () {
      expect(
        read('lib/account/widget/cookie.dart'),
        contains('isToonkotsuHost(host)'),
      );
      expect(
        read('lib/account/widget/cookie.dart'),
        contains('isToonkotsuHost(_targetHost)'),
      );
      expect(
        read('lib/identity/widget/desktop_session.dart'),
        contains('isToonkotsuHost(widget.identity.host)'),
      );
    });
  });

  group('§737 guest bot check', () {
    test('honest message pushes to website session', () {
      final String message = toonkotsuErrorMessage(403);
      expect(message, contains('bot check'));
      expect(message, contains('sign in'));
      expect(message, isNot(contains('browse as guest later')));
    });

    test('retry + Latest fallback wired', () {
      final String client = read('lib/post/data/client.dart');
      expect(client, contains('§737 guest bot check'));
      expect(client, contains('latestFellBack'));
    });
  });
}
