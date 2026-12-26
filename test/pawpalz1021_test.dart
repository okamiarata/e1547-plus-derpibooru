import 'dart:convert';
import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1021 (Okami 2026-12-25 19:53 CST): «Pawpalz no
/// funciona» — Search Failed posts with the saved
/// session on build §999–§1015, after §965/§974/§984.
/// The HAR feed request carries no Cookie: auth is
/// the long opaque x-xsrf-token alone.
void main() {
  test('§1021 longest token wins over short cookie xsrf', () {
    final String long = 'a' * 340;
    final Map<String, String> headers = {
      'cookie': 'session=abc; XSRF-TOKEN=shorttok123',
      'x-fluffyhoof-web-storage-session': jsonEncode({'auth_token': long}),
    };
    expect(pawpalzXsrfTokenFromHeaders(headers), long);
    expect(pawpalzApiHeaders(headers)['x-xsrf-token'], long);
    // Lone short cookie token still works (§984).
    expect(
      pawpalzXsrfTokenFromHeaders({'cookie': 'XSRF-TOKEN=tok123'}),
      'tok123',
    );
  });

  test('§1021 hidden script scans storage, token stays in page', () {
    final String script = pawpalzHiddenScript(
      url: 'https://www.pawpalz.us/api/v1/feed?sort=recent&page=1',
      savedToken: 'saved',
    );
    expect(script, contains('localStorage'));
    expect(script, contains('sessionStorage'));
    expect(script, contains("'x-xsrf-token': token"));
    expect(script, contains('x-date'));
    expect(script, contains('hasToken'));
    // Only status/presence/body come back, never the token.
    expect(script, isNot(contains('token: token')));
    // Script parses as JS (node --check shape §931).
    final File tmp = File('${Directory.systemTemp.path}/pawpalz1021_script.js')
      ..writeAsStringSync('async function run(post) {\n$script\n}');
    final ProcessResult result = Process.runSync('node', ['--check', tmp.path]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
  });

  test('§1021 api reads fall back to hidden leg, logged', () {
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(client, contains('pawpalzHiddenScript('));
    expect(client, contains('PawPalzFeed leg=hidden outcome='));
    expect(client, contains("pageUrl: 'https://www.pawpalz.us/'"));
  });
}
