import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1338 Home page 1 uses HAR-proven paged route, never bare /comix/', () {
    expect(batCaveListUrl('', 1), 'https://batcave.biz/comix/page/1/');
    expect(batCaveListUrl('', 2), 'https://batcave.biz/comix/page/2/');
    // Hot/character sisters unchanged.
    expect(batCaveListUrl('order:rank', 1), 'https://batcave.biz/watched/');
    expect(
      batCaveListUrl('character:202-wolverine', 1),
      'https://batcave.biz/character/202-wolverine/',
    );
  });
  test('§1338 Characters sister uses paged route', () {
    expect(batCaveCharactersUrl, 'https://batcave.biz/characters/page/1/');
    final String src = File('lib/post/data/batcave.dart').readAsStringSync();
    // §1346: bare forms exist only as the alternate
    // first-page fallback, never as the primary route.
    expect(batCaveListUrl('', 1), isNot('https://batcave.biz/comix/'));
    expect(batCaveCharactersUrl, isNot('https://batcave.biz/characters/'));
  });
  test('§1338 Dio 404 falls to hidden leg, real content only', () {
    expect(
      batCaveHtmlHasContent('<a href="/82-absolute-carnage.html">x</a>'),
      isTrue,
    );
    expect(batCaveHtmlHasContent('<title>404 BatCave</title>'), isFalse);
    final String src = File('lib/post/data/batcave.dart').readAsStringSync();
    expect(src, contains('e.response?.statusCode == 404'));
    expect(src, contains('batCaveHtmlHasContent(hidden)'));
  });
}
