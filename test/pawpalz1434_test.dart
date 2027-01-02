import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1434 (Okami 2027-01-01 21:26 CST Android, build
/// §1407–§1432): feed empty data=0 me=0 signed=true
/// lens=340,988,340,340. No *token-named candidate
/// passed /me; scan every long cookie value (except
/// refresh/expiry/fcm) and accept the HAR
/// authentication-status: active /me verdict.
void main() {
  test('§1434 live token under other cookie name feeds', () {
    final String stale = 's' * 340;
    final String real = 'b' * 340;
    final String script = pawpalzHiddenScript(
      url: 'https://www.pawpalz.us/api/v1/feed?sort=recent&page=1',
      savedToken: stale,
    );
    final File tmp = File('${Directory.systemTemp.path}/pawpalz1434.js')
      ..writeAsStringSync('''
global.window = {localStorage: {length: 0, key: () => null,
    getItem: () => null},
  sessionStorage: {length: 0, key: () => null, getItem: () => null}};
global.document = {cookie: 'sessionid=$real; refreshToken=${'r' * 340}',
  querySelector: () => null};
global.fetch = async (url, opts) => {
  const ok = opts.headers['x-xsrf-token'] === '$real';
  if (String(url).includes('/api/v1/me')) {
    return {status: 200,
      headers: {get: (n) => ok && n === 'authentication-status'
        ? 'active' : null},
      text: async () => JSON.stringify({data: ok ? {} : null})};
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
  });
}
