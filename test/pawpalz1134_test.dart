import 'package:e1547/post/data/pawpalz.dart';
import 'package:e1547/shared/data/session_error.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1134 PawPalz Spanish reconnect error asks sign-in', () {
    const String error =
        'PawPalz no devolvió publicaciones legibles con tu '
        'sesión guardada; no se borró. Reconecta la sesión '
        'web en Editar cuenta y reintenta.';
    expect(sessionErrorNeedsSignIn(error), isTrue);
    expect(
      autoWebSessionShouldOpen(
        isDesktop: true,
        errorText: error,
        alreadyOpened: false,
      ),
      isTrue,
    );
    expect(
      autoWebSessionShouldOpen(
        isDesktop: true,
        errorText: error,
        alreadyOpened: true,
      ),
      isFalse,
    );
  });

  test('§1134 hidden script scans cookie tokens too', () {
    final String script = pawpalzHiddenScript(
      url: 'https://www.pawpalz.us/api/v1/feed?sort=recent&page=1',
    );
    expect(script, contains('document.cookie'));
    expect(script, contains('x-xsrf-token'));
  });
}
