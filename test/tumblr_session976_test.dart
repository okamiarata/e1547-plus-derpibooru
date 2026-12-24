import 'package:e1547/shared/data/custom_hosts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§976 Tumblr guest nunca enciende Confirm', () {
    // Okami 2026-12-24 14:55 CST: guest page with
    // Regístrate/Inicia sesión lit «Session detected».
    // Candidate guest cookies, account hrefs and an
    // auth-shaped storage token must not light it.
    expect(
      customHostCaptureSessionReady(
        cookies: const {'logged_in': '0', 'pfs': 'guest', 'uid': 'x'},
        pageHtml:
            'Regístrate Inicia sesión https://www.tumblr.com/dashboard '
            'https://www.tumblr.com/settings',
        pageUrl: 'https://www.tumblr.com/',
        host: 'www.tumblr.com',
        expectedUsername: 'okamiarata',
        webStorage: const {'auth.token': 'aaaaaaaaaaaaaaaaaaaaaaaaaaaa'},
      ),
      isFalse,
    );
    expect(
      customHostCaptureSessionReady(
        cookies: const {'pfs': 'guest'},
        pageHtml: 'Log in Sign up https://www.tumblr.com/dashboard',
        pageUrl: 'https://www.tumblr.com/login',
        host: 'www.tumblr.com',
      ),
      isFalse,
    );
    // No logged_in=1 and no logout: markers alone prove
    // nothing on this host.
    expect(
      customHostCaptureSessionReady(
        cookies: const {'pfs': 'guest'},
        pageHtml: 'https://www.tumblr.com/dashboard',
        pageUrl: 'https://www.tumblr.com/dashboard',
        host: 'www.tumblr.com',
      ),
      isFalse,
    );
  });

  test('§976 Tumblr sesión real enciende, guardado al toque', () {
    expect(
      customHostCaptureSessionReady(
        cookies: const {'logged_in': '1', 'pfs': 'real'},
        pageHtml: 'https://www.tumblr.com/dashboard',
        pageUrl: 'https://www.tumblr.com/dashboard',
        host: 'www.tumblr.com',
      ),
      isTrue,
    );
    expect(
      customHostCaptureSessionReady(
        cookies: const {'pfs': 'real'},
        pageHtml: 'https://www.tumblr.com/inbox Log out',
        pageUrl: 'https://www.tumblr.com/dashboard',
        host: 'www.tumblr.com',
      ),
      isTrue,
    );
  });

  test('§976 hermanas sin regresión: AnimeOnsen §969 sigue', () {
    expect(
      customHostCaptureSessionReady(
        cookies: const {'session': 'x'},
        pageHtml: 'Account verified Watch List Logout',
        pageUrl: 'https://www.animeonsen.xyz/account',
        host: 'www.animeonsen.xyz',
      ),
      isTrue,
    );
  });
}
