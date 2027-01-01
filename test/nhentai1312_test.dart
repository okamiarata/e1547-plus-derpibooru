import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1312 hidden bound covers runner internal 30 s', () {
    expect(nhentaiHiddenRunnerTimeout.inSeconds, greaterThan(30));
    final source = File('lib/post/data/nhentai.dart').readAsStringSync();
    expect(source, isNot(contains('Duration(seconds: 15)')));
    expect(
      'timeout(nhentaiHiddenRunnerTimeout)'.allMatches(source).length,
      greaterThanOrEqualTo(4),
    );
  });

  test('§1312 favorites hidden script Bearer candidates in-page', () {
    final script = nhentaiFavoritesHiddenScript(page: 2);
    expect(script, contains('/api/v2/favorites?page=2'));
    expect(script, contains("startsWith('access_token=')"));
    expect(script, contains("'authorization': 'Bearer ' + token"));
    expect(script, contains('auth: auth'));
    expect(script, isNot(contains('token: token')));
  });

  test('§1312 favorites leg prefers runner, fetcher Bearer fallback', () {
    final source = File('lib/post/data/nhentai.dart').readAsStringSync();
    expect(source, contains('nhentaiFavoritesHiddenScript(page: page)'));
    expect(source, contains("if (access != null) 'Authorization'"));
    expect(source, contains('status=\$status auth=\$auth'));
  });
}
