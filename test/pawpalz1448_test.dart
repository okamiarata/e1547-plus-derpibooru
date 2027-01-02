import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1448 (Okami 2027-01-02 09:54 CST Android, build
/// §1433–§1445): reconnected before the log, still
/// feed empty data=0 me=0 signed=true
/// lens=340,988,340,340 seeded=8 storage=0. The HARs
/// are sanitized exports (every Cookie line stripped),
/// so §1021/§1357 token-only was never proven: the
/// SPA fetch sends cookies same-origin. Probe/feed
/// each candidate with cookies first, omit fallback;
/// Dio cookie belt returns beside the long token.
void main() {
  test('§1448 candidate only active with cookies feeds', () {
    final String stale = 's' * 340;
    final String real = 'b' * 340;
    final String script = pawpalzHiddenScript(
      url: 'https://www.pawpalz.us/api/v1/feed?sort=recent&page=1',
      savedToken: stale,
    );
    final File tmp = File('${Directory.systemTemp.path}/pawpalz1448.js')
      ..writeAsStringSync('''
global.window = {localStorage: {length: 0, key: () => null,
    getItem: () => null},
  sessionStorage: {length: 0, key: () => null, getItem: () => null}};
global.document = {cookie: 'prefixToken=$real; ' +
  'refreshToken=${'r' * 340}',
  querySelector: () => null};
global.fetch = async (url, opts) => {
  const ok = opts.headers['x-xsrf-token'] === '$real' &&
    opts.credentials === 'include';
  if (String(url).includes('/api/v1/me')) {
    return {status: 200,
      headers: {get: (n) => ok && n === 'authentication-status'
        ? 'active' : null},
      text: async () => JSON.stringify({data: ok ? {id: 1} : null})};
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
    expect(result.stdout, contains('"cred":"include"'));
  });

  test('§1448 Dio headers carry cookie beside long token', () {
    final String long = 'a' * 340;
    final Map<String, String> headers = pawpalzApiHeaders({
      'Cookie': 'laravel_session=x; prefixToken=$long',
    });
    expect(headers['x-xsrf-token'], long);
    expect(headers['Cookie'], contains('laravel_session=x'));
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(client, contains(r'cred=$hiddenCred'));
  });
}
