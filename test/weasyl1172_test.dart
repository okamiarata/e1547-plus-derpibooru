import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // §1172: desktop probe page (innerText + hrefs) of the
  // signed-in Weasyl home Okami sent 2026-12-29 23:41 CST,
  // with a session cookie name outside the generic
  // candidate gate.
  const String signedProbe =
      'Submit Browse Marketplace Search Welcome, Some User '
      'sfw off settings log out '
      'https://www.weasyl.com/submit '
      'https://www.weasyl.com/browse '
      'https://www.weasyl.com/control '
      'https://www.weasyl.com/signout';
  const Map<String, String> cookies = {'WZL': 'abc'};

  test('§1172 signed-in probe page lights own proof', () {
    expect(
      weasylCaptureSessionReady(cookies: cookies, pageHtml: signedProbe),
      isTrue,
    );
    // Generic proof is the one that missed it on PC.
    expect(
      customHostCaptureSessionReady(
        cookies: cookies,
        pageHtml: signedProbe,
        pageUrl: 'https://www.weasyl.com/',
        host: 'weasyl.com',
      ),
      isFalse,
    );
  });

  test('§1172 guest and transport-only never light', () {
    const String guestProbe =
        'Submit Browse Marketplace Search Log in Register '
        'https://www.weasyl.com/login '
        'https://www.weasyl.com/register';
    expect(
      weasylCaptureSessionReady(cookies: cookies, pageHtml: guestProbe),
      isFalse,
    );
    expect(
      weasylCaptureSessionReady(
        cookies: const {'cf_clearance': 'x', '_ga': 'y'},
        pageHtml: signedProbe,
      ),
      isFalse,
    );
    expect(
      weasylCaptureSessionReady(
        cookies: cookies,
        pageHtml: '$signedProbe type="password"',
      ),
      isFalse,
    );
  });

  test('§1172 mobile outerHTML spellings still light', () {
    expect(
      weasylCaptureSessionReady(
        cookies: const {'session': 'abc'},
        pageHtml: '<a href="/logout">Log out</a>',
      ),
      isTrue,
    );
    expect(
      weasylCaptureSessionReady(
        cookies: const {'session': 'abc'},
        pageHtml: '<a href="/following/SomeUser">x</a>',
        expectedUsername: 'someuser',
      ),
      isTrue,
    );
  });

  test('§1172 itch twin own proof on desktop probe shape', () {
    expect(
      itchCaptureSessionReady(
        cookies: const {'itchio': 'abc'},
        pageHtml:
            'https://itch.io/my-feed https://itch.io/my-collections',
        pageUrl: 'https://itch.io/',
      ),
      isTrue,
    );
    expect(
      itchCaptureSessionReady(
        cookies: const {'itchio': 'abc'},
        pageHtml: 'Log in Register',
        pageUrl: 'https://itch.io/login',
      ),
      isFalse,
    );
  });
}
