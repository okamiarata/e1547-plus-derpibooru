import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1381 (Okami 2027-01-01 11:35 CST Android, build
/// §1352–§1375: «Pero pawpalz sigue sin cargar»,
/// SessionDetect ready): §1357 widened the hidden
/// script past the executor's unnamed 40 s default;
/// the caller named 55 s only on its own .timeout().
void main() {
  test('§1381 bound reaches executor, caller waits queue slack', () {
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(client, contains('timeout: pawpalzHiddenRunnerTimeout,'));
    expect(
      client,
      contains(').timeout(pawpalzHiddenRunnerTimeout + pawpalzQueueSlack);'),
    );
    expect(client, contains('timeout: pawpalzLikeHiddenRunnerTimeout,'));
    expect(
      client,
      contains(
        ').timeout(pawpalzLikeHiddenRunnerTimeout + pawpalzQueueSlack);',
      ),
    );
    expect(pawpalzQueueSlack, const Duration(seconds: 15));
    // Script worst case fits the executor bound:
    // 4 omit + 2 rescan + 1 include fetches at 4 s
    // abort + 2.5 s rescan wait, navigation room left.
    const int worstScriptMs = 7 * 4000 + 2500;
    expect(worstScriptMs, lessThan(pawpalzHiddenRunnerTimeout.inMilliseconds));
    final String script = pawpalzHiddenScript(
      url: 'https://www.pawpalz.us/api/v1/feed?sort=recent&page=1',
      savedToken: 'saved',
    );
    expect(script, contains('ctl.abort(), 4000'));
    expect(script, isNot(contains('ctl.abort(), 6000')));
  });

  test('§1381 PawPalz UA fallback is browser, never app agent', () {
    final String dio = File('lib/client/data/dio.dart').readAsStringSync();
    final int pawpalz = dio.indexOf('§984/§1381: PawPalz');
    final int browserFallback = dio.indexOf(
      'browserUserAgentForPlatform',
      pawpalz,
    );
    expect(pawpalz, greaterThan(0));
    expect(browserFallback, greaterThan(pawpalz));
    // The old §984 app-agent fallback entry is gone.
    expect(dio, isNot(contains('// §984: PawPalz session was minted')));
  });
}
