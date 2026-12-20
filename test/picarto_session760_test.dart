import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §760 Picarto session false negative (Okami 2026-12-19
/// 23:50 CST): signed-in home, avatar + notifications
/// visible, check opaque. Guest never lights (§728).
void main() {
  bool ready({required Map<String, String> cookies, required String page}) =>
      customHostCaptureSessionReady(
        cookies: cookies,
        pageHtml: page,
        pageUrl: 'https://picarto.tv/',
        host: 'picarto.tv',
      );

  test('signed-in Picarto home lights the check', () {
    expect(
      ready(
        cookies: const {'picarto_auth': 'x', 'cookie_consent': 'yes'},
        page:
            'Explore Following Notifications '
            'https://picarto.tv/settings/connections/following '
            'https://picarto.tv/notifications '
            'We use cookies Accept',
      ),
      isTrue,
    );
    // Cookie name outside the generic candidate pattern.
    expect(
      ready(
        cookies: const {'remember_web_abc': 'x'},
        page: 'https://picarto.tv/okamiarata/profile Notifications',
      ),
      isTrue,
    );
  });

  test('guest Picarto never lights', () {
    expect(
      ready(
        cookies: const {'picarto_auth': 'guest', '_ga': 'x'},
        page: 'Explore Log in Sign up https://picarto.tv/explore/stream',
      ),
      isFalse,
    );
    expect(
      ready(
        cookies: const {'cookie_consent': 'yes', '_ga': 'x'},
        page: 'Notifications https://picarto.tv/settings/connections/following',
      ),
      isFalse,
    );
    expect(
      ready(
        cookies: const {'picarto_auth': 'x'},
        page: '<input type="password"> Log in',
      ),
      isFalse,
    );
  });
}
