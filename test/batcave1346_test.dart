import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1346 alternate first-page forms both ways, sisters swept', () {
    expect(
      batCaveAlternateFirstPageUrl('https://batcave.biz/comix/page/1/'),
      'https://batcave.biz/comix/',
    );
    expect(
      batCaveAlternateFirstPageUrl('https://batcave.biz/comix/'),
      'https://batcave.biz/comix/page/1/',
    );
    expect(
      batCaveAlternateFirstPageUrl('https://batcave.biz/characters/page/1/'),
      'https://batcave.biz/characters/',
    );
    expect(
      batCaveAlternateFirstPageUrl('https://batcave.biz/characters/'),
      'https://batcave.biz/characters/page/1/',
    );
    // Page 2+ and detail routes have no alternate.
    expect(
      batCaveAlternateFirstPageUrl('https://batcave.biz/comix/page/2/'),
      isNull,
    );
    expect(
      batCaveAlternateFirstPageUrl(
        'https://batcave.biz/82-absolute-carnage.html',
      ),
      isNull,
    );
  });
  test('§1346 404 tries both forms hidden, content verdict logged', () {
    final String src = File('lib/post/data/batcave.dart').readAsStringSync();
    expect(src, contains('batCaveAlternateFirstPageUrl(url)'));
    expect(src, contains('content=\${hidden != null'));
    expect(src, contains('_batCaveRememberDioWall(url)'));
    expect(src, contains('_batCaveDioWalled(url)'));
    // Styled 404 still never counts as content.
    expect(batCaveHtmlHasContent('<title>404 BatCave</title>'), isFalse);
  });
  test('§1346 Home route unchanged §1338, scroll paged', () {
    expect(batCaveListUrl('', 1), 'https://batcave.biz/comix/page/1/');
    expect(batCaveListUrl('', 2), 'https://batcave.biz/comix/page/2/');
    expect(batCaveCharactersUrl, 'https://batcave.biz/characters/page/1/');
  });
}
