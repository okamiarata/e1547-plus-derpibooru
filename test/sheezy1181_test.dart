import 'package:e1547/post/data/custom_hosts.dart';
import 'package:e1547/shared/data/website_document.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1181 usable only real Sheezy page, never wall/login', () {
    expect(sheezyHtmlUsable('<a href="/user/gallery/slug">x</a>'), isTrue);
    expect(sheezyHtmlUsable('Just a moment cf-challenge'), isFalse);
    expect(
      sheezyHtmlUsable('Sign in to Sheezy <a href="/login?return=/">'),
      isFalse,
    );
    expect(sheezyHtmlUsable(''), isFalse);
  });

  test('§1181 error honest signed-in, session kept', () {
    final String e = sheezyBrowseError(403);
    expect(e, contains('403'));
    expect(e, contains('no se borró'));
    expect(e.toLowerCase(), isNot(contains('guest')));
  });

  test('§1181 hidden document own host only, no reader null', () async {
    expect(await sheezyHiddenDocument('https://example.com/browse'), isNull);
    expect(
      await sheezyHiddenDocument('https://sheezy.art/browse?q=%3Edate'),
      isNull,
    );
  });

  test('§1181 log: storage seed script sets both stores', () {
    final String js = hiddenSeedWebStorageJs({'auth-token': 'x'});
    expect(js, contains('localStorage.setItem'));
    expect(js, contains('sessionStorage.setItem'));
    expect(hiddenSeedWebStorageJs(const {}), isEmpty);
  });
}
