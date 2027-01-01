import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1349 (Okami 2026-12-31 20:59 CST PC log, build
/// §1322–§1343): SessionSave saved, storage=0, hidden
/// feed 200 empty token=present seeded=10 twice.
void main() {
  test('§1349 prefixed token cookie wins over short xsrf', () {
    final String long = 'a' * 340;
    final String refresh = 'r' * 400;
    final Map<String, String> headers = {
      'Cookie':
          'XSRF-TOKEN=short; laravel_session=abc; '
          'yA0JuFD6n6zkC1refreshToken=$refresh; '
          'yA0JuFD6n6zkC1dateExpiredToken=2027-01-01; '
          'yA0JuFD6n6zkC1token="$long"',
    };
    expect(pawpalzXsrfTokenFromHeaders(headers), long);
    expect(pawpalzApiHeaders(headers)['x-xsrf-token'], long);
  });

  test('§1349 cookie jars merge, later jar wins per name', () {
    final String? merged = pawpalzDedupedCookie({
      'Cookie': 'a=old; b=keep; a=twin-ignored',
      'cookie': 'a=new; c=added',
    });
    expect(merged, contains('a=new'));
    expect(merged, contains('b=keep'));
    expect(merged, contains('c=added'));
    expect(merged, isNot(contains('a=old')));
  });

  test('§1349 hidden script tries past 200-empty data', () {
    final String script = pawpalzHiddenScript(
      url: 'https://www.pawpalz.us/api/v1/feed?sort=recent&page=1',
      savedToken: 'saved',
    );
    expect(script, contains('dataCount > 0'));
    expect(script, contains('tries: tries'));
    expect(script, contains('dataCount: dataCount'));
    expect(script, isNot(contains('body.includes')));
    final File tmp = File('${Directory.systemTemp.path}/pawpalz1349.js')
      ..writeAsStringSync('async function run(post) {\n$script\n}');
    final ProcessResult result = Process.runSync('node', [
      '--check',
      tmp.path,
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(client, contains(r'tries=$hiddenTries data=$hiddenDataCount'));
  });
}
