import 'package:e1547/shared/data/custom_hosts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // §1220: VGen signed-in home (avatar/bell/basket,
  // icon-only nav) never lit Confirm on PC.
  const signedPage =
      'Commission Shop Challenge VSONA Search for a service, tag, or artist '
      'For the love of human creativity '
      'fluffyhoofs-hrefs: https://vgen.co/commission https://vgen.co/shop '
      'Notifications Messages Baskets';
  const guestPage =
      'Commission Shop Challenge VSONA Log in Sign up '
      'For the love of human creativity '
      'fluffyhoofs-hrefs: https://vgen.co/login '
      'Notifications Messages Baskets';

  test('signed home with a real cookie lights Confirm', () {
    expect(
      customHostCaptureSessionReady(
        cookies: const {'vgen_account': 'x'},
        pageHtml: signedPage,
        pageUrl: 'https://vgen.co/',
        host: 'vgen.co',
      ),
      isTrue,
    );
  });

  test('guest prompt vetoes hidden labels and guest cookies', () {
    expect(
      customHostCaptureSessionReady(
        cookies: const {'vgen_account': 'x'},
        pageHtml: guestPage,
        pageUrl: 'https://vgen.co/',
        host: 'vgen.co',
      ),
      isFalse,
    );
  });

  test('login page and alien popup never prove', () {
    expect(
      customHostCaptureSessionReady(
        cookies: const {'vgen_account': 'x'},
        pageHtml: '$signedPage type="password"',
        pageUrl: 'https://vgen.co/login',
        host: 'vgen.co',
      ),
      isFalse,
    );
    expect(
      customHostCaptureSessionReady(
        cookies: const {'vgen_account': 'x'},
        pageHtml: signedPage,
        pageUrl: 'https://example.com/',
        host: 'vgen.co',
      ),
      isFalse,
    );
  });

  test('transport-only cookies never prove', () {
    expect(
      customHostCaptureSessionReady(
        cookies: const {'cf_clearance': 'x', '_ga': 'y', 'currency': 'MXN'},
        pageHtml: signedPage,
        pageUrl: 'https://vgen.co/',
        host: 'vgen.co',
      ),
      isFalse,
    );
  });
}
