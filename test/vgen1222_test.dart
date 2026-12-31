import 'package:e1547/shared/data/custom_hosts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // §1222: signed home, icons named only in svg title /
  // sr-only button text, session in IndexedDB (no
  // readable cookie/token), hidden guest labels after
  // the hrefs marker must not veto.
  const signed =
      'Commission Shop For the love of human creativity '
      'fluffyhoofs-hrefs: https://vgen.co/commission '
      'Notifications Messages Baskets Log in Sign up '
      'fluffyhoofs-header-imgs=2';
  const guest =
      'Commission Shop Log in Sign up '
      'fluffyhoofs-hrefs: https://vgen.co/login '
      'Notifications Messages Baskets '
      'fluffyhoofs-header-imgs=1';
  test('signed trio + avatar, no cookie, lights', () {
    expect(
      customHostCaptureSessionReady(
        cookies: const {'currency': 'MXN'},
        pageHtml: signed,
        pageUrl: 'https://vgen.co/',
        host: 'vgen.co',
      ),
      isTrue,
    );
  });
  test('visible guest prompt never lights', () {
    expect(
      customHostCaptureSessionReady(
        cookies: const {'vgen_account': 'x'},
        pageHtml: guest,
        pageUrl: 'https://vgen.co/',
        host: 'vgen.co',
      ),
      isFalse,
    );
  });
  test('probe harvests svg titles and header imgs', () {
    expect(customHostCaptureProbeScript, contains('svg title'));
    expect(customHostCaptureProbeScript, contains('fluffyhoofs-header-imgs='));
  });
}
