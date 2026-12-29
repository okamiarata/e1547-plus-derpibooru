import 'package:e1547/post/data/custom_hosts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1154 guest usable only real browse, never wall', () {
    expect(
      artistAlleyGuestHtmlUsable(
        '<h1>All art</h1><img src="https://cdn.artistalley.org/x/640w.webp">',
      ),
      isTrue,
    );
    expect(artistAlleyGuestHtmlUsable('Just a moment...'), isFalse);
    expect(artistAlleyGuestHtmlUsable(''), isFalse);
    expect(artistAlleyGuestHtmlUsable('<html>shell</html>'), isFalse);
  });

  test('§1154 error honest guest, optional session only', () {
    final String e = artistAlleyGuestError(403);
    expect(e, contains('403'));
    expect(e, contains('público sin iniciar sesión'));
    expect(e, contains('opcional'));
    expect(e, isNot(contains('No posts')));
  });

  test('§1154 error honest signed-in, session kept', () {
    final String e = artistAlleyBrowseError(403, signedIn: true);
    expect(e, contains('403'));
    expect(e, contains('con tu sesión'));
    expect(e, contains('no se borró'));
    expect(e, contains('Edit account'));
    expect(e, isNot(contains('como guest')));
    expect(e, isNot(contains('No posts')));
  });

  test('§1154 hidden document own host only, no reader null', () async {
    expect(await artistAlleyHiddenDocument('https://example.com/browse'), isNull);
    expect(
      await artistAlleyHiddenDocument('https://artistalley.org/browse?sort=newest'),
      isNull,
    );
  });
}
