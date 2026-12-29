import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1152 Tailspace PC 403 tras iniciar sesión', () {
    test('walled error survives friendly rewrite, asks sign-in', () {
      final String error = tailspaceWalledError(403, signedIn: true);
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
      final String error = tailspaceWalledError(403, signedIn: false);
      expect(error, isNot(contains('was not deleted')));
      expect(friendlySourceError(error), error);
    });
    test('hidden answer usable only as a real page', () {
      expect(tailspaceHtmlUsable('<a href="/c/x">Tailspace</a>'), isTrue);
      expect(tailspaceHtmlUsable(''), isFalse);
      expect(tailspaceHtmlUsable('Just a moment...'), isFalse);
    });
    test('hidden leg refuses non-Tailspace hosts', () async {
      expect(await tailspaceHiddenDocument('https://example.com/'), isNull);
      expect(await tailspaceHiddenDocument('https://tailspace.com/'), isNull);
    });
  });
}
