import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1412 (Okami 2027-01-01 17:17 CST, HAR PawPalz
/// login Drive): capture starts signed in (no login
/// POST, Cookie stripped); SPA proves session with
/// GET /api/v1/me before GET /api/v1/feed?sort=recent
/// &page=1, x-xsrf-token 340 + x-date, no Cookie,
/// authentication-status active, feed data=10. A stale
/// 340 twin still fed 200 data=0 (§1399 shape rank),
/// so candidates are probed against /me in-page and
/// the active one feeds first.
void main() {
  test('§1412 script probes /me, active token feeds first', () {
    final String stale = 's' * 340;
    final String real = 'b' * 340;
    final String script = pawpalzHiddenScript(
      url: 'https://www.pawpalz.us/api/v1/feed?sort=recent&page=1',
      savedToken: stale,
    );
    expect(script, contains("fetch('/api/v1/me'"));
    expect(script, contains('me: meActive'));
    final File tmp = File('${Directory.systemTemp.path}/pawpalz1412.js')
      ..writeAsStringSync('''
const store = {length: 1, key: (i) => 'xtoken',
  getItem: (k) => '$real'};
global.window = {localStorage: store,
  sessionStorage: {length: 0, key: () => null, getItem: () => null}};
global.document = {cookie: '', querySelector: () => null};
global.fetch = async (url, opts) => {
  const ok = opts.headers['x-xsrf-token'] === '$real' &&
    opts.credentials === 'include';
  if (String(url).includes('/api/v1/me')) {
    return {status: 200, text: async () =>
      JSON.stringify({data: ok ? {id: 7} : null})};
  }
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
    expect(result.stdout, contains('"me":1'));
    expect(result.stdout, contains('"tries":1'));
  });

  test('§1412 headers keep HAR shape, cookie belt §1448', () {
    final Map<String, String> headers = pawpalzApiHeaders({
      'cookie': 'yytoken=${'b' * 340}; laravel_session=x',
    });
    expect(headers['x-xsrf-token']!.length, 340);
    expect(headers['Cookie'], contains('laravel_session=x'));
    expect(headers['Accept'], 'application/json, text/plain, */*');
    expect(headers['x-date'], isNotEmpty);
  });
}
