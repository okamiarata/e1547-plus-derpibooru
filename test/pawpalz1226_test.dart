import 'dart:io';
import 'package:e1547/post/data/pawpalz.dart';
import 'package:flutter_test/flutter_test.dart';
void main() {
  test('§1226 saved token first, poll, cap 3', () {
    final String feed = pawpalzHiddenScript(
      url: 'https://www.pawpalz.us/api/v1/feed?sort=recent&page=1',
      savedToken: 'saved-token');
    expect(feed, contains('i < 16'));
    expect(feed.indexOf('ordered.push(saved)'),
        lessThan(feed.indexOf('for (const c of candidates)')));
    expect(feed, contains('ordered.length >= 3'));
    final String like = pawpalzLikeHiddenScript(
        type: 'photo', itemId: 1, like: true, savedToken: 'saved-token');
    expect(like.indexOf('ordered.push(saved)'),
        lessThan(like.indexOf('for (const c of')));
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(client, contains('detail=\${hiddenSessionJsErrorDetail(e)}'));
  });
}
