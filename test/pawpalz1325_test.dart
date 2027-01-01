import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// §1325 (Okami 2026-12-31 18:58 CST, PC build
/// §1310–§1321): PawPalz signed in, Confirm lit, tap
/// answered "session is incomplete". The desktop saver
/// wrote the jar but its hand-kept host list missed
/// PawPalz (§1166 class), so the verdict fell through
/// to the empty sessionCookieNames check.
void main() {
  final String desktop = File(
    'lib/identity/widget/desktop_session.dart',
  ).readAsStringSync();

  test('§1325 custom saver verdict is jar/storage written', () {
    expect(desktop, contains('if (sessionCookieNames.isEmpty)'));
    expect(
      desktop,
      contains('cookies.values.any((value) => value.isNotEmpty)'),
    );
    expect(desktop, contains('encodedStorage != null'));
    // The hand-kept host list that kept missing hosts
    // (§1166 Inkbunny…, §1325 PawPalz) is gone.
    expect(desktop, isNot(contains('isInkbunnyHost(identity.host) ||')));
  });

  test('§1325 own-session proofs stay untouched', () {
    expect(desktop, contains('furAffinityCaptureHasSession(cookies.keys)'));
    // §1330: FANBOX proof moved to pixivFamilySaveVerdict
    // (judged by captured service, not identity host).
    expect(desktop, contains('pixivFamilySaveVerdict('));
    expect(desktop, contains('redditCaptureHasSession(cookies.keys)'));
    // Named-cookie savers keep their name check.
    expect(desktop, contains('sessionCookieNames.any('));
  });

  test('§1325 custom saver still passes no cookie names', () {
    final int start = desktop.indexOf(
      'Future<bool> saveCustomHostDesktopWebSession',
    );
    final String saver = desktop.substring(start, start + 600);
    expect(saver, contains('sessionCookieNames: const {}'));
  });
}
