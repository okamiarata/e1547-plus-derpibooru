import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// §1327 (Okami 2026-12-31 19:03 CST, PC build
/// §1310–§1321): «tambien tumblr da error al intentar
/// guardar sesión» — Confirm answered "session is
/// incomplete". Same class as §1325 PawPalz: Tumblr
/// rides the custom saver (no session cookie names),
/// the jar was written, and the old hand-kept host
/// list verdict fell through to the empty-names check.
void main() {
  final String desktop = File(
    'lib/identity/widget/desktop_session.dart',
  ).readAsStringSync();

  test('§1327 Tumblr named in the §1325 verdict fix', () {
    expect(desktop, contains('§1327'));
    expect(desktop, contains('if (sessionCookieNames.isEmpty)'));
    expect(
      desktop,
      contains('cookies.values.any((value) => value.isNotEmpty)'),
    );
    expect(desktop, contains('encodedStorage != null'));
  });

  test('§1327 Tumblr readiness/probe legs stay wired', () {
    // Confirm lights via the custom-host proof and the
    // visible-text probe; the save verdict was the only
    // broken leg.
    expect(desktop, contains('isTumblrHost(widget.identity.host)'));
    expect(desktop, contains('customHostCaptureSessionReady('));
  });

  test('§1327 own-session proofs stay untouched', () {
    expect(desktop, contains('furAffinityCaptureHasSession(cookies.keys)'));
    // §1330: FANBOX proof moved to pixivFamilySaveVerdict
    // (judged by captured service, not identity host).
    expect(desktop, contains('pixivFamilySaveVerdict('));
    expect(desktop, contains('sessionCookieNames.any('));
    // Failed save keeps the page open with the notice
    // (§1314); a saved verdict closes it.
    expect(desktop, contains(r"outcome=${saved ? 'saved' : 'not-saved'}"));
  });
}
