import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1132 auto web session on PC', () {
    test('desktop session error opens once', () {
      expect(
        autoWebSessionShouldOpen(
          isDesktop: true,
          errorText: 'This source needs a website session.',
          alreadyOpened: false,
        ),
        isTrue,
      );
      expect(
        autoWebSessionShouldOpen(
          isDesktop: true,
          errorText: 'This source needs a website session.',
          alreadyOpened: true,
        ),
        isFalse,
      );
    });

    test('phone and non-session errors never auto-open', () {
      expect(
        autoWebSessionShouldOpen(
          isDesktop: false,
          errorText: 'Please sign in again.',
          alreadyOpened: false,
        ),
        isFalse,
      );
      expect(
        autoWebSessionShouldOpen(
          isDesktop: true,
          errorText: 'The source took too long to answer.',
          alreadyOpened: false,
        ),
        isFalse,
      );
    });

    test('bare 403 names sign-in so the opener can act', () {
      final String friendly = friendlySourceError(
        'DioException: status code of 403',
      );
      expect(sessionErrorNeedsSignIn(friendly), isTrue);
    });

    test('FurAffinity ready without cf_clearance when page proves', () {
      const String html =
          '<body><div class="mobile-navigation">'
          '<div class="nav-ac-container">'
          '<article class="nav-ac-content">'
          '<div class="mobile-nav-content-container">'
          '<div class="aligncenter"><h2>'
          '<a href="/user/okamiarata/">Okami</a>'
          '</h2></div></div></article></div></div></body>';
      expect(
        furAffinityCaptureSessionReady(
          cookies: const {'a': 'x', 'b': 'y'},
          pageHtml: html,
        ),
        isTrue,
      );
      // Guest page never lights it, cookies or not.
      expect(
        furAffinityCaptureSessionReady(
          cookies: const {'a': 'x', 'b': 'y', 'cf_clearance': 'z'},
          pageHtml: '<body>Log in</body>',
        ),
        isFalse,
      );
    });

    test('key separates source and account', () {
      final String a = autoWebSessionKey(
        host: 'https://www.furaffinity.net',
        username: 'okamiarata',
        errorText: 'website session',
      );
      final String b = autoWebSessionKey(
        host: 'https://www.furaffinity.net',
        username: 'other',
        errorText: 'website session',
      );
      expect(a, isNot(b));
    });
  });
}
