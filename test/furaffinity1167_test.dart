import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1167 FurAffinity active session Confirm PC', () {
    test('stored session opens seeded home, none opens login', () {
      expect(furAffinityCaptureInitialPath(hasStoredSession: true), '/');
      expect(furAffinityCaptureInitialPath(hasStoredSession: false), '/login/');
      final String desktop = File(
        'lib/identity/widget/desktop_session.dart',
      ).readAsStringSync();
      final String mobile = File(
        'lib/identity/widget/session.dart',
      ).readAsStringSync();
      expect(desktop, contains('furAffinityCaptureInitialPath'));
      expect(mobile, contains('furAffinityCaptureInitialPath'));
    });

    test('signed nav above login form proves login', () {
      const String page =
          '<body><nav><a href="/browse/">Browse</a>'
          '<a href="/user/someone/"><img alt=""></a>'
          '<a href="/controls/">Settings</a>'
          '<a href="/logout/">Log Out</a></nav>'
          '<h1>Login to Fur Affinity</h1>'
          '<a href="/login/">Log In</a></body>';
      expect(furAffinityCapturePageProvesLogin(page), isTrue);
      expect(
        furAffinityCaptureSessionReady(
          cookies: const {'a': 'x', 'b': 'y'},
          pageHtml: page,
        ),
        isTrue,
      );
    });

    test('guest login page never proves login', () {
      const String guest =
          '<body><nav><a href="/login/">Log In</a>'
          '<a href="/register/">Register</a></nav>'
          '<h1>Login to Fur Affinity</h1>'
          '<a href="/user/someone/">Someone</a></body>';
      expect(furAffinityCapturePageProvesLogin(guest), isFalse);
      expect(
        furAffinityCaptureSessionReady(
          cookies: const {'a': 'x', 'b': 'y'},
          pageHtml: guest,
        ),
        isFalse,
      );
    });

    test('loggedin avatar with empty alt names the user', () {
      const String page =
          '<body><a href="/user/someone/">'
          '<img class="loggedin_user_avatar" alt=""></a>'
          '<h1>Login to Fur Affinity</h1></body>';
      expect(
        furAffinityLoggedInUser(furAffinityParseHtml(page))?.username,
        'someone',
      );
      expect(furAffinityCapturePageProvesLogin(page), isTrue);
    });
  });
}
