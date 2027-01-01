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
    // §1401: nav/root distinct routes before guest
    // repeats; variants live in the leg plan.
    final List<String> plan = batCaveHiddenLegPlan(
      'https://batcave.biz/comix/page/1/',
      hasSession: true,
    );
    expect(plan, containsAll(['nav', 'nav-guest']));
    expect(src, contains('_hiddenNavLeg('));
    expect(plan.indexOf('nav'), lessThan(plan.indexOf('nav-guest')));
    expect(batCaveHtmlHasContent('<title>404 BatCave</title>'), isFalse);
    expect(batCaveFirstPage404Error(), contains('navegación'));
    expect(batCaveFirstPage404Error(), contains('HAR sanitizado'));
  });
}
