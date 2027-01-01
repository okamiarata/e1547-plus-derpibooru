import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1359 root fallback is comix-only, never Characters/detail', () {
    expect(
      batCaveRootFallbackUrl('https://batcave.biz/comix/page/1/'),
      'https://batcave.biz/',
    );
    expect(
      batCaveRootFallbackUrl('https://batcave.biz/comix/'),
      'https://batcave.biz/',
    );
    expect(
      batCaveRootFallbackUrl('https://batcave.biz/characters/page/1/'),
      isNull,
    );
    expect(batCaveRootFallbackUrl('https://batcave.biz/comix/page/2/'), isNull);
    expect(
      batCaveRootFallbackUrl('https://batcave.biz/82-absolute-carnage.html'),
      isNull,
    );
  });
  test('§1359 guest and root legs tried, variant logged', () {
    final String src = File('lib/post/data/batcave.dart').readAsStringSync();
    // §1401: variants live in batCaveHiddenLegPlan now.
    expect(
      batCaveHiddenLegPlan(
        'https://batcave.biz/comix/page/1/',
        hasSession: true,
      ),
      containsAll(['guest', 'root-guest']),
    );
    expect(src, contains(r'variant=$variant'));
    expect(src, contains('_hiddenContentLegs('));
    // Styled 404 still never counts as content.
    expect(batCaveHtmlHasContent('<title>404 BatCave</title>'), isFalse);
  });
  test('§1359 exhausted first page names the Home HAR honestly', () {
    expect(batCaveFirstPage404Error(), contains('HAR sanitizado'));
    expect(batCaveFirstPage404Error(), contains('no se borró'));
    expect(batCaveListUrl('', 1), 'https://batcave.biz/comix/page/1/');
  });
}
