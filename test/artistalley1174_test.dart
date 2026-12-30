import 'package:e1547/shared/data/custom_hosts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  bool ready({
    Map<String, String> cookies = const {'aa_session': 'x'},
    required String html,
    String? user,
  }) => customHostCaptureSessionReady(
    cookies: cookies,
    pageHtml: html,
    pageUrl: 'https://artistalley.org/',
    expectedUsername: user,
    host: 'artistalley.org',
  );

  test('§1174 signed home Fresh for you lights Confirm', () {
    expect(
      ready(
        html:
            'Artist Alley Search art, artists and fandoms Trending '
            'Fresh for you Browse all Ending soon See all',
      ),
      isTrue,
    );
    expect(
      ready(
        html: 'Artist Alley https://artistalley.org/@someone Trending',
        user: 'someone',
      ),
      isTrue,
    );
  });

  test('§1174 guest home never lights', () {
    expect(
      ready(
        cookies: const {'_ga': 'x'},
        html:
            'The platform that artists deserve Start exploring '
            'Apply to sell New on Artist Alley Sign in',
      ),
      isFalse,
    );
    expect(ready(html: 'Fresh for you Sign in Create account'), isFalse);
    expect(ready(cookies: const {}, html: 'Fresh for you'), isFalse);
  });

  test('§1174 alien page never proves Artist Alley', () {
    expect(
      customHostCaptureSessionReady(
        cookies: const {'aa_session': 'x'},
        pageHtml: 'Fresh for you',
        pageUrl: 'https://example.com/',
        host: 'artistalley.org',
      ),
      isFalse,
    );
  });
}
