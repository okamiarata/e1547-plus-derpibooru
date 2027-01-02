import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1357 (Okami 2027-01-01 09:24 CST PC log, build
/// §1344–§1351): feed empty tries=3 data=0 token
/// present, SessionSave saved right before the retry.
/// The §1349 limit fired; honest legs first: HAR
/// token-only shape, name-aware cookie scan, rescan.
void main() {
  test('§1357 long token travels token-only, short keeps cookie', () {
    // §1448: sanitized HARs never proved token-only;
    // the cookie belt rides beside the long token now.
    final String long = 'a' * 340;
    final Map<String, String> headers = pawpalzApiHeaders({
      'Cookie': 'laravel_session=guest; yA0JuFD6n6zkC1token=$long',
    });
    expect(headers['x-xsrf-token'], long);
    expect(headers['Cookie'], contains('laravel_session=guest'));
    expect(headers, isNot(contains(pawpalzTokenOnlyHeader)));
    final Map<String, String> short = pawpalzApiHeaders({
      'cookie': 'session=abc; XSRF-TOKEN=short',
    });
    expect(short['Cookie'], contains('session=abc'));
    expect(short, isNot(contains(pawpalzTokenOnlyHeader)));
    final String dio = File('lib/client/data/dio.dart').readAsStringSync();
    expect(dio, contains('options.headers.remove(pawpalzTokenOnlyHeader)'));
  });

  test('§1357 hidden script include-first, name scan, rescan, lens', () {
    final String script = pawpalzHiddenScript(
      url: 'https://www.pawpalz.us/api/v1/feed?sort=recent&page=1',
      savedToken: 'saved',
    );
    // §1448: cookies first per candidate, omit fallback.
    expect(script, contains("tryToken(token, 'include')"));
    expect(script, contains("tryToken(ordered[0], 'omit')"));
    expect(script, contains("name.includes('refresh')"));
    expect(script, contains('lens: ordered.map'));
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(client, contains(r'lens=$hiddenLens'));
    final String like = pawpalzLikeHiddenScript(
      type: 'photo',
      itemId: 1,
      like: true,
      savedToken: 'saved',
    );
    expect(like, contains("[t, 'include']"));
    expect(like, contains("[ordered[0], 'omit']"));
  });

  test('§1357 script executed: junk twins skipped, real token wins', () {
    final String real = 'b' * 340;
    final String junk = 'r' * 400;
    final String script = pawpalzHiddenScript(
      url: 'https://www.pawpalz.us/api/v1/feed?sort=recent&page=1',
      savedToken: 'w' * 340,
    );
    final File tmp = File('${Directory.systemTemp.path}/pawpalz1357.js')
      ..writeAsStringSync('''
const calls = [];
global.window = {localStorage: {length: 0, key: () => null, getItem: () => null},
  sessionStorage: {length: 0, key: () => null, getItem: () => null}};
global.document = {cookie: 'yA0JuFD6n6zkC1refreshToken=$junk; ' +
  'yA0JuFD6n6zkC1dateExpiredToken=$junk; yA0JuFD6n6zkC1token=$real'};
global.fetch = async (url, opts) => {
  calls.push(opts.credentials + ':' + opts.headers['x-xsrf-token'].length);
  const ok = opts.headers['x-xsrf-token'] === '$real' &&
    opts.credentials === 'include';
  return {status: 200, text: async () =>
    JSON.stringify({data: ok ? [{id: 1}] : []})};
};
async function run(post) {
$script
}
run((s) => { console.log(s); console.log(calls.join(' ')); });
''');
    final ProcessResult result = Process.runSync('node', [tmp.path]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(result.stdout, contains('"dataCount":1'));
    expect(result.stdout, contains('"lens":"340,340"'));
    expect(result.stdout, isNot(contains('400')));
  });
}
