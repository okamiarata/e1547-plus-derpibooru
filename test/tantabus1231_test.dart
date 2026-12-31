import 'dart:io';

import 'package:e1547/post/data/philomena_desktop.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // §1231 (Okami 2026-12-30 15:55 CST, Tantabus PC build
  // §1190–§1221: «Tambien da error en tantabus, parece que
  // el problema es en todas las fuentes basadas en
  // philomena en pc»): same build, same root as Derpibooru
  // §1230 — the headless async-result death (§1223
  // predicate) before the bridge answer. Sweep: every
  // Philomena host rides the one shared write leg.
  test('§1231 every Philomena host recognized, one family', () {
    for (final host in [
      'derpibooru.org',
      'tantabus.ai',
      'furbooru.org',
      'ponybooru.org',
      'https://tantabus.ai',
    ]) {
      expect(isPhilomenaHost(host), isTrue, reason: host);
    }
    expect(philomenaHosts, hasLength(4));
  });

  test('§1231 async death predicate both plugin spellings', () {
    expect(
      isAsyncScriptResultError(
        'PlatformException(failed to evaluate javascript., '
        'Unsupported result type)',
      ),
      isTrue,
    );
    expect(
      isAsyncScriptResultError(
        'PlatformException(javascript_error, '
        'Unsupported result type)',
      ),
      isTrue,
    );
    // Real JS errors still propagate.
    expect(
      isAsyncScriptResultError(
        'PlatformException(failed to evaluate javascript., '
        'ReferenceError: x is not defined)',
      ),
      isFalse,
    );
  });

  test('§1231 fave/vote/comment share the one desktop write leg', () {
    final post = File('lib/post/data/client.dart').readAsStringSync();
    final comment =
        File('lib/comment/data/client.dart').readAsStringSync();
    final desktop =
        File('lib/post/data/philomena_desktop.dart').readAsStringSync();
    // No per-host branch in either caller: host passes through.
    expect(post, contains('PhilomenaDesktopWebExecutor.write('));
    expect(post, contains('host: identity.host'));
    expect(comment, contains('PhilomenaDesktopWebExecutor.write('));
    expect(comment, contains('host: identity.host'));
    // Headless leg awaits bridge on async death; full-seed
    // retry (§1224/§1230) lives in the shared write().
    expect(desktop, contains('isAsyncScriptResultError(error)'));
    expect(desktop, contains('philomenaWriteRetryFullSeedOnThrow'));
    // §1266: seed/retry helpers live in shared philomena.dart
    // so the Android leg runs the same two passes.
    final shared =
        File('lib/shared/data/philomena.dart').readAsStringSync();
    expect(shared, contains('philomenaWriteSeedCookies('));
  });

  test('§1231 write script host-agnostic markers', () {
    final script = philomenaWriteScript(
      path: '/images/1/fave',
      method: 'POST',
      channelName: 'PhilomenaWebResult',
    );
    expect(script, contains('csrf-token'));
    expect(script, contains('/profiles/'));
    expect(script, contains('/sessions/new'));
    expect(script, isNot(contains('tantabus')));
    expect(script, isNot(contains('derpibooru')));
  });
}
