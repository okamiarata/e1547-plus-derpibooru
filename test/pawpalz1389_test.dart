import 'dart:convert';
import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1389 (Okami 2027-01-01 14:05 CST PC, build
/// §1352–§1375): feed hidden empty tries=3 data=0
/// token=present, SessionDetect ready, SessionSave
/// saved, retry identical — and no lens= in the log,
/// so that PC binary predates §1357. Local legs:
/// rotation poll past the single 2.5 s rescan, and
/// name-aware storage extraction (refresh twin).
void main() {
  test('§1389 storage refresh twin never shadows real token', () {
    final String real = 'b' * 340;
    final String junk = 'r' * 400;
    final String? token = pawpalzXsrfTokenFromHeaders({
      'x-fluffyhoof-web-storage-session': jsonEncode({
        'yA0JuFD6n6zkC1refreshToken': junk,
        'yA0JuFD6n6zkC1dateExpiredToken': junk,
        'yA0JuFD6n6zkC1token': real,
      }),
    });
    expect(token, real);
  });

  test('§1389 script polls rotation, signed/rotated envelope', () {
    final String script = pawpalzHiddenScript(
      url: 'https://www.pawpalz.us/api/v1/feed?sort=recent&page=1',
      savedToken: 'saved',
    );
    expect(script, contains('rotated = true'));
    expect(script, contains('signed: signed'));
    expect(script, contains('i < 20'));
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(client, contains(r'rotated=$hiddenRotated signed=$hiddenSigned'));
  });

  test('§1389 script executed: late rotation wins', () {
    final String real = 'b' * 340;
    final String stale = 'w' * 340;
    final String script = pawpalzHiddenScript(
      url: 'https://www.pawpalz.us/api/v1/feed?sort=recent&page=1',
      savedToken: stale,
    );
    final File tmp = File('${Directory.systemTemp.path}/pawpalz1389.js')
      ..writeAsStringSync('''
let cookie = 'yA0JuFD6n6zkC1token=$stale';
setTimeout(() => { cookie = 'yA0JuFD6n6zkC1token=$real; ' +
  'yA0JuFD6n6zkC1mfx_just_logged_in=1'; }, 3200);
global.window = {localStorage: {length: 0, key: () => null, getItem: () => null},
  sessionStorage: {length: 0, key: () => null, getItem: () => null}};
global.document = {get cookie() { return cookie; },
  querySelector: () => null};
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
    expect(result.stdout, contains('"rotated":true'));
    expect(result.stdout, contains('"signed":true'));
  });
}
