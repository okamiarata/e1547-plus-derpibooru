import 'package:e1547/shared/data/hosts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1183 ych.art sign-in with e621', () {
    test('e621 OAuth hop allowed only from ych.art capture', () {
      expect(
        captureHostNavigationAllowed(
          'ych.art',
          Uri.parse('https://e621.net/oauth/authorize?client_id=x'),
        ),
        isTrue,
      );
      expect(
        captureHostNavigationAllowed(
          'https://ych.art',
          Uri.parse('https://e621.net/session/new'),
        ),
        isTrue,
      );
      // Not a general popup destination for other captures.
      expect(
        captureHostNavigationAllowed(
          'pawchive.pw',
          Uri.parse('https://e621.net/oauth/authorize'),
        ),
        isFalse,
      );
      // Ad hosts stay refused from ych.art too.
      expect(
        captureHostNavigationAllowed(
          'ych.art',
          Uri.parse('https://www.aliexpress.com/item/1'),
        ),
        isFalse,
      );
      // Return leg to ych.art stays allowed.
      expect(
        captureHostNavigationAllowed(
          'ych.art',
          Uri.parse('https://ych.art/auth/e621/callback?code=x'),
        ),
        isTrue,
      );
    });

    test('e621 page is external round-trip only for ych.art', () {
      expect(
        captureExternalAuthHost(
          'ych.art',
          Uri.parse('https://e621.net/oauth/authorize'),
        ),
        isTrue,
      );
      expect(
        captureExternalAuthHost(
          'ych.art',
          Uri.parse('https://ych.art/login'),
        ),
        isFalse,
      );
      expect(
        captureExternalAuthHost(
          'e621.net',
          Uri.parse('https://e621.net/session/new'),
        ),
        isFalse,
      );
    });

    test('adblock lets e621 through only on ych.art, same frame', () {
      final String ych = captureAdblockScript('ych.art');
      expect(ych, contains("'e621.net'"));
      expect(ych, contains('location.href = u.href'));
      final String paw = captureAdblockScript('pawchive.pw');
      expect(paw, isNot(contains('e621.net')));
      expect(paw, isNot(contains('location.href = u.href')));
    });
  });
}
