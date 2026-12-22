import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§885 ToonKotsu attempts are time-bounded', () {
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    final int start = client.indexOf('Future<Response> _toonkotsuGet');
    final String section = client.substring(start, start + 12000);
    expect(section, contains('.timeout(const Duration(seconds: 20))'));
    expect(section, contains('on TimeoutException'));
    expect(
      '.timeout(const Duration(seconds: 25))'.allMatches(section).length,
      greaterThanOrEqualTo(2),
    );
    expect(client, contains('apiPage <= 20'));
  });
}
