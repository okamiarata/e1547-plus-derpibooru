import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1180: Pawchive false session after blocked popup —
/// guest home, hidden logout href in DOM.
void main() {
  bool ready(String page, {String url = 'https://pawchive.pw/'}) =>
      customHostCaptureSessionReady(
        cookies: const {'session_id': 'guest'},
        pageHtml: page,
        pageUrl: url,
        host: 'https://pawchive.pw',
        expectedUsername: 'okamiarata',
      );

  test('§1180 guest home hidden logout href never lights', () {
    expect(
      ready(
        'Home Creators Search Recent Missing Random Posts DMs '
        'Popular Tags Importer Import FAQ Account Login Register '
        'Pawchive is a public archiver based on Kemono '
        'fluffyhoofs-hrefs: https://pawchive.pw/account/login '
        'https://pawchive.pw/account/register '
        'https://pawchive.pw/account/logout '
        'https://pawchive.pw/account/favorites',
      ),
      isFalse,
    );
  });

  test('§1180 outerHTML fallback Login+Register vetoes', () {
    expect(
      ready(
        '<nav>Account Login Register</nav> '
        '<a href="/account/logout">Logout</a>',
      ),
      isFalse,
    );
  });

  test('§1180 visible Logout still lights', () {
    expect(
      ready(
        'Home Creators Posts Account okamiarata Favorites Logout '
        'fluffyhoofs-hrefs: https://pawchive.pw/account/logout',
      ),
      isTrue,
    );
    // §767 kept: Logout beside a footer Log in lights.
    expect(ready('Artists Posts Logout Log in'), isTrue);
  });

  test('§1180 probe script separates visible text from hrefs', () {
    expect(customHostCaptureProbeScript, contains('fluffyhoofs-hrefs:'));
    expect(
      customHostCaptureProbeScript.indexOf('innerText'),
      lessThan(customHostCaptureProbeScript.indexOf('fluffyhoofs-hrefs:')),
    );
  });
}
