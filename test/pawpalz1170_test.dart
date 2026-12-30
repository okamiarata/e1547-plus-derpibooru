import 'dart:io';

import 'package:e1547/post/data/pawpalz.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1170 hidden feed leg is seeded like the like leg', () {
    final String client = File(
      'lib/post/data/client.dart',
    ).readAsStringSync();
    final int feed = client.indexOf('pawpalzHiddenScript(');
    expect(feed, greaterThan(0));
    final String around = client.substring(
      feed > 600 ? feed - 600 : 0,
      feed + 200,
    );
    expect(around, contains('seedCookies: seed'));
    expect(around, contains('waitForLoad: true'));
    expect(client, contains(r'seeded=${seed.length}'));
  });

  test('§1170 saved token guaranteed a try in both scripts', () {
    final String feed = pawpalzHiddenScript(
      url: 'https://www.pawpalz.us/api/v1/feed?sort=recent&page=1',
      savedToken: 'saved-token',
    );
    expect(feed, contains('ordered.push(saved)'));
    expect(feed, isNot(contains('candidates.slice(0, 6)) {')));
    final String like = pawpalzLikeHiddenScript(
      type: 'photo',
      itemId: 1,
      like: true,
      savedToken: 'saved-token',
    );
    expect(like, contains('ordered.push(saved)'));
    expect(like, contains('AbortSignal.timeout(8000)'));
  });

  test('§1170 cookie twins collapse first-wins', () {
    expect(
      pawpalzDedupedCookie({
        'Cookie': 'sess=fresh; other=1; sess=stale',
      }),
      'sess=fresh; other=1',
    );
    expect(pawpalzDedupedCookie(null), isNull);
    expect(
      pawpalzApiHeaders({'cookie': 'a=1; a=2'})['Cookie'],
      'a=1',
    );
  });
}
