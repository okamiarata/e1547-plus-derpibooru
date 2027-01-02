import 'package:e1547/shared/data/hosts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1445 pony.fm sign-in via Poniverse', () {
    test('Poniverse OAuth hop allowed only from pony.fm capture', () {
      expect(
        captureHostNavigationAllowed(
          'pony.fm',
          Uri.parse('https://poniverse.net/oauth/authorize?client_id=x'),
        ),
        isTrue,
      );
      expect(
        captureHostNavigationAllowed(
          'https://pony.fm',
          Uri.parse('https://pony.fm/auth/oauth?code=x'),
        ),
        isTrue,
      );
      expect(
        captureHostNavigationAllowed(
          'pawchive.pw',
          Uri.parse('https://poniverse.net/oauth/authorize'),
        ),
        isFalse,
      );
      expect(
        captureHostNavigationAllowed(
          'pony.fm',
          Uri.parse('https://www.aliexpress.com/item/1'),
        ),
        isFalse,
      );
    });

    test('Poniverse page is external round-trip only for pony.fm', () {
      expect(
        captureExternalAuthHost(
          'pony.fm',
          Uri.parse('https://poniverse.net/oauth/authorize'),
        ),
        isTrue,
      );
      expect(
        captureExternalAuthHost('pony.fm', Uri.parse('https://pony.fm/')),
        isFalse,
      );
    });

    test('adblock lets Poniverse through only on pony.fm, same frame', () {
      final String pony = captureAdblockScript('pony.fm');
      expect(pony, contains("'poniverse.net'"));
      expect(pony, contains('location.href = u.href'));
      final String paw = captureAdblockScript('pawchive.pw');
      expect(paw, isNot(contains('poniverse.net')));
    });
  });
}
