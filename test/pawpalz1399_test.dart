import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1399 (Okami 2027-01-01 15:14 CST Android, build
/// §1376–§1394): Failed to load posts with the saved
/// session, SessionDetect ready. Longest-wins let
/// longer junk twins shadow the 340-char HAR token,
/// and the hidden script scanned Web Storage blind
/// (refresh/dateExpired twins crowded the try cap;
/// cookie scan was name-aware since §1357, storage
/// never was — Dart twin fixed §1389).
void main() {
  test('§1399 extractor ranks 340 shape over longer junk', () {
    final String real = 'b' * 340;
    final String junk = 'j' * 500;
    expect(
      pawpalzXsrfTokenFromHeaders({
        'cookie': 'xxtoken=$junk; yytoken=$real',
      }),
      real,
    );
    // Lone short cookie token still works (§984).
    expect(
      pawpalzXsrfTokenFromHeaders({'cookie': 'XSRF-TOKEN=short'}),
      'short',
    );
  });

  test('§1399 script executed: storage twins skipped, real wins', () {
    final String real = 'b' * 340;
    final String junk = 'r' * 400;
    final String stale = 'w' * 500;
    final String script = pawpalzHiddenScript(
      url: 'https://www.pawpalz.us/api/v1/feed?sort=recent&page=1',
      savedToken: stale,
    );
    expect(script, contains("lower.includes('refresh')"));
    final File tmp = File('${Directory.systemTemp.path}/pawpalz1399.js')
      ..writeAsStringSync('''
const store = {length: 3,
  key: (i) => ['xrefreshToken', 'xdateExpiredToken', 'xtoken'][i],
  getItem: (k) => k === 'xtoken' ? '$real' : '$junk'};
global.window = {localStorage: store,
  sessionStorage: {length: 0, key: () => null, getItem: () => null}};
global.document = {cookie: '', querySelector: () => null};
global.fetch = async (url, opts) => {
  const ok = opts.headers['x-xsrf-token'] === '$real' &&
    opts.credentials === 'omit';
  return {status: 200, text: async () =>
    JSON.stringify({data: ok ? [{id: 1}] : []})};
};
async function run(post) {
$script
}
run((s) => { console.log(s); });
''');
    final ProcessResult result = Process.runSync('node', [tmp.path]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(result.stdout, contains('"dataCount":1'));
    expect(result.stdout, isNot(contains('400')));
  });
}
