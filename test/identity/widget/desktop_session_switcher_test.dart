import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// Desktop Pixiv sign-in (2026-12-08): the login page lives on
/// accounts.pixiv.net, not www (404), duplicate jar cookies
/// resolve to the www/signed values, and the top source
/// switcher names source + user (or Anonymous) on wide layouts.
void main() {
  WebviewCookie cookie(String name, String value, String domain) =>
      WebviewCookie(
        name: name,
        value: value,
        domain: domain,
        path: '/',
        expires: null,
        secure: true,
        httpOnly: true,
        sessionOnly: false,
      );

  test('Pixiv desktop sign-in opens the accounts login URL', () {
    const Identity identity = Identity(
      id: 1,
      host: 'https://www.pixiv.net',
      username: '4242',
      headers: null,
    );
    final PixivDesktopSessionCapturePage page = PixivDesktopSessionCapturePage(
      identity: identity,
    );
    expect(page.signInUrl, 'https://accounts.pixiv.net/login');
    expect(page.signInUrl, pixivLoginUrl);
    expect(page.signInPath, isNull);
    // FANBOX/BOOTH own links, not Pixiv (Okami 2026-12-11).
    expect(
      PixivDesktopSessionCapturePage(
        identity: identity,
        service: 'fanbox',
      ).signInUrl,
      fanboxHomeUrl,
    );
    expect(
      PixivDesktopSessionCapturePage(
        identity: identity,
        service: 'booth',
      ).signInUrl,
      boothHomeUrl,
    );
  });

  test('desktop cookie selection prefers www and signed session', () {
    final Map<String, String> selected = selectDesktopSessionCookies([
      cookie('PHPSESSID', '4242%5Ftoken', 'www.pixiv.net'),
      cookie('PHPSESSID', 'guest-mint', 'accounts.pixiv.net'),
      cookie('cf_clearance', 'accounts-clearance', 'accounts.pixiv.net'),
      cookie('cf_clearance', 'www-clearance', 'www.pixiv.net'),
      cookie('other', 'parent', '.pixiv.net'),
      cookie('other', 'accounts', 'accounts.pixiv.net'),
    ], identityHost: 'https://www.pixiv.net');
    expect(selected['PHPSESSID'], '4242_token');
    expect(selected['cf_clearance'], 'www-clearance');
    expect(selected['other'], 'parent');
  });

  test('switcher label names source and user or Anonymous', () {
    expect(
      identitySwitcherLabel(
        const Identity(
          id: 1,
          host: 'https://www.pixiv.net',
          username: null,
          headers: null,
        ),
      ),
      'Pixiv · Anonymous',
    );
    expect(
      identitySwitcherLabel(
        const Identity(
          id: 2,
          host: 'https://www.pixiv.net',
          username: '4242',
          headers: null,
        ),
      ),
      'Pixiv · 4242',
    );
  });

  test('desktop Pixiv selection drops a sibling-only clearance', () {
    // Only accounts minted a clearance; saving it for www
    // poisoned signed-in reads (phone 2026-12-08).
    final Map<String, String> selected = selectDesktopSessionCookies([
      cookie('PHPSESSID', '4242_token', 'www.pixiv.net'),
      cookie('cf_clearance', 'accounts-clearance', 'accounts.pixiv.net'),
      cookie('__cf_bm', 'accounts-bm', 'accounts.pixiv.net'),
    ], identityHost: 'https://www.pixiv.net');
    expect(selected['PHPSESSID'], '4242_token');
    expect(selected.containsKey('cf_clearance'), isFalse);
    expect(selected.containsKey('__cf_bm'), isFalse);
  });
}
