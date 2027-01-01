import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1401 distinct routes before guest repeats, deduped guest', () {
    expect(
      batCaveHiddenLegPlan(
        'https://batcave.biz/comix/page/1/',
        hasSession: true,
      ),
      [
        'seeded',
        'seeded-alt',
        'root',
        'nav',
        'guest',
        'guest-alt',
        'root-guest',
        'nav-guest',
      ],
    );
    expect(
      batCaveHiddenLegPlan(
        'https://batcave.biz/comix/page/1/',
        hasSession: false,
      ),
      ['seeded', 'seeded-alt', 'root', 'nav'],
    );
    expect(
      batCaveHiddenLegPlan(
        'https://batcave.biz/characters/page/1/',
        hasSession: false,
      ),
      ['seeded', 'seeded-alt', 'nav'],
    );
    expect(
      batCaveHiddenLegPlan(
        'https://batcave.biz/comix/page/2/',
        hasSession: true,
      ),
      ['seeded'],
    );
  });
  test('§1401 nav exact link wins, root cards count, ms logged', () {
    final String script = batCaveNavScript(characters: false);
    expect(script, contains('exact'));
    expect(script, contains("path === '/' + want + '/'"));
    expect(script, contains('root itself is the listing'));
    final String src = File('lib/post/data/batcave.dart').readAsStringSync();
    expect(src, contains('batCaveHiddenLegPlan('));
    expect(src, contains(r'ms=${watch.elapsedMilliseconds}'));
    expect(batCaveHtmlHasContent('<title>404 BatCave</title>'), isFalse);
  });
}
