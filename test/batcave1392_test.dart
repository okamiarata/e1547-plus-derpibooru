import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1392 nav script follows site link, never guessed route', () {
    final String comix = batCaveNavScript(characters: false);
    expect(comix, contains("'comix'"));
    expect(comix, contains('link.click()'));
    expect(comix, contains('no-link'));
    expect(comix, contains('no-content'));
    expect(comix, isNot(contains('do=cat')));
    final String chars = batCaveNavScript(characters: true);
    expect(chars, contains("'characters'"));
  });
  test('§1392 nav legs after root, variant logged, content only', () {
    final String src = File('lib/post/data/batcave.dart').readAsStringSync();
    expect(src, contains("variant: 'nav'"));
    expect(src, contains("variant: 'nav-guest'"));
    expect(src, contains('_hiddenNavLeg('));
    expect(
      src.indexOf("variant: 'root-guest'"),
      lessThan(src.indexOf("variant: 'nav'")),
    );
    expect(batCaveHtmlHasContent('<title>404 BatCave</title>'), isFalse);
    expect(batCaveFirstPage404Error(), contains('navegación'));
    expect(batCaveFirstPage404Error(), contains('HAR sanitizado'));
  });
}
