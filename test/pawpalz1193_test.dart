import 'dart:convert';
import 'dart:io';

import 'package:e1547/post/data/pawpalz.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1193 hidden feed and like seed Web Storage', () {
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    final int feed = client.indexOf('pawpalzHiddenScript(');
    expect(client.substring(feed - 800, feed + 200),
        contains('seedWebStorage: storage'));
    final int like = client.indexOf('pawpalzLikeHiddenScript(');
    expect(client.substring(like, like + 600),
        contains('seedWebStorage: customHostWebStorageRawEntries'));
    expect(client, contains(r'storage=${storage.length}'));
  });

  test('§1193 candidate budget fits runner timeout', () {
    final String feed = pawpalzHiddenScript(
      url: 'https://www.pawpalz.us/api/v1/feed?sort=recent&page=1',
      savedToken: 'saved-token',
    );
    expect(feed, contains('ordered.length >= 3')); // §1226 cap
    expect(feed, contains('ordered.push(saved)'));
    expect(feed, isNot(contains('AbortSignal.timeout')));
    final String like = pawpalzLikeHiddenScript(
      type: 'photo', itemId: 1, like: true, savedToken: 'saved-token');
    expect(like, contains('ordered.length >= 3')); // §1226 cap
    expect(like, isNot(contains('AbortSignal.timeout')));
  });

  test('§1193 nested storage token found under any key', () {
    final String token = 'a' * 340;
    final String? found = pawpalzXsrfTokenFromHeaders({
      'x-fluffyhoof-web-storage-session': jsonEncode({
        'persist:root': jsonEncode({'session': {'value': token}}),
      }),
    });
    expect(found, token);
  });
}
