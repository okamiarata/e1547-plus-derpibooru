import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1266 mobile write script uses JavaScriptChannel bridge', () {
    final script = philomenaWriteScript(
      path: '/images/1/fave',
      method: 'POST',
      channelName: 'PhilomenaWebResult',
      postBody: 'PhilomenaWebResult.postMessage(value)',
    );
    expect(script, contains('PhilomenaWebResult.postMessage(value)'));
    expect(script, isNot(contains('window.desktopWebview')));
    // Signed-in marker wait + guest honesty (§1216), shared.
    expect(script, contains("post('guest')"));
    expect(script, contains('/profiles/'));
  });

  test('§1266 desktop bridge unchanged by default', () {
    final script = philomenaWriteScript(
      path: '/images/1/fave',
      method: 'POST',
      channelName: 'PhilomenaWebResult',
    );
    expect(script, contains('window.desktopWebview'));
  });

  test('§1266 mobile leg seeded two-pass like desktop', () {
    final web = File('lib/post/data/philomena_web.dart').readAsStringSync();
    expect(web, contains('seedCookies: seed'));
    expect(web, contains('philomenaWriteSeedCookies('));
    expect(web, contains('philomenaWriteRetryFullSeed('));
    expect(web, contains('philomenaWriteRetryFullSeedOnThrow'));
    expect(web, contains("result == 'guest'"));
    final client = File('lib/post/data/client.dart').readAsStringSync();
    expect(client, contains('PhilomenaWebExecutor.write('));
    expect(client, contains('host: identity.host'));
  });
}
