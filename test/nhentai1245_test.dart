import 'dart:io';

import 'package:e1547/post/data/nhentai.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1245 favorites read takes HAR XHR shape', () {
    final options = nhentaiFavoritesOptions(
      'sessionid=fixture; csrftoken=fixture; sessionid=stale',
    );
    final headers = options!.headers!;
    expect(headers['Referer'], 'https://nhentai.net/favorites/');
    expect(headers['X-Requested-With'], 'XMLHttpRequest');
    expect(headers['Accept'], 'application/json');
    expect(headers['Cookie'], 'sessionid=fixture; csrftoken=fixture');
    final source = File('lib/post/data/nhentai.dart').readAsStringSync();
    expect(source, contains('options: nhentaiFavoritesOptions(cookie)'));
  });

  test('§1245 adblock blocks blank popunder and alien form', () {
    final script = captureAdblockScript('nhentai.net');
    expect(script, contains('about:|data:|blob:'));
    expect(script, contains("addEventListener('submit'"));
    // OAuth popup with a real provider URL stays allowed.
    expect(script, contains('accounts.google.com'));
  });
}
