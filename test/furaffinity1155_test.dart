import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1155 FurAffinity PC session detect/persist', () {
    const String desktopProfile =
        '<body><nav><a href="/browse/">Browse</a></nav>'
        '<userpage-nav-header><username>'
        '<div class="c-usernameBlock">'
        '<a class="c-usernameBlock__displayName" '
        'href="/user/someone/">Someone</a></div></username>'
        '</userpage-nav-header>'
        '<a href="/gallery/someone/">Gallery</a>'
        '<a href="/controls/profile/">Edit Profile</a></body>';

    test('desktop own profile proves login without mobile nav', () {
      expect(furAffinityCapturePageProvesLogin(desktopProfile), isTrue);
      expect(
        furAffinityCaptureSessionReady(
          cookies: const {'a': 'x', 'b': 'y'},
          pageHtml: desktopProfile,
        ),
        isTrue,
      );
    });

    test('guest viewing a profile never proves login', () {
      const String guestProfile =
          '<body><a href="/login/">Log In</a>'
          '<a href="/gallery/someone/">Gallery</a></body>';
      expect(furAffinityCapturePageProvesLogin(guestProfile), isFalse);
      expect(
        furAffinityCaptureSessionReady(
          cookies: const {'a': 'x', 'b': 'y'},
          pageHtml: guestProfile,
        ),
        isFalse,
      );
    });

    test('desktop capture decodes embedded outerHTML and logs stored', () {
      final String source = File(
        'lib/identity/widget/desktop_session.dart',
      ).readAsStringSync();
      expect(
        source,
        contains('decodeJavaScriptString(result)?.trim()'),
      );
      expect(source, contains("stored="));
      expect(source, contains('already saved in FluffyHoofs'));
    });
  });
}
