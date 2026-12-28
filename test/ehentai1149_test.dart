import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1149 e-hentai web sesión 403 PC', () {
    test('walled error survives friendly rewrite, asks sign-in', () {
      final String error = ehentaiWalledError(
        'https://e-hentai.org/',
        status: 403,
        signedIn: true,
      );
      expect(error, contains('HTTP 403'));
      expect(error, contains('was not deleted'));
      expect(friendlySourceError(error), error);
      expect(sessionErrorNeedsSignIn(error), isTrue);
      expect(
        autoWebSessionShouldOpen(
          isDesktop: true,
          errorText: error,
          alreadyOpened: false,
        ),
        isTrue,
      );
    });

    test('guest walled error never claims a saved session', () {
      final String error = ehentaiWalledError(
        'https://e-hentai.org/',
        status: 403,
        signedIn: false,
      );
      expect(error, isNot(contains('was not deleted')));
      expect(friendlySourceError(error), error);
    });

    test('hidden answer usable only as a real page', () {
      expect(
        ehentaiHtmlUsable('<a href="/g/123/abcdef0123/">g</a>'),
        isTrue,
      );
      expect(ehentaiHtmlUsable(''), isFalse);
      expect(ehentaiHtmlUsable('Just a moment...'), isFalse);
      expect(ehentaiHtmlUsable('sad panda'), isFalse);
    });

    test('hidden leg refuses non-family hosts', () async {
      expect(await ehentaiHiddenDocument('https://www.pixiv.net/'), isNull);
      expect(await ehentaiHiddenDocument('https://e-hentai.org/'), isNull);
    });
  });
}
