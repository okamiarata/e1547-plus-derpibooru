import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// §1334 (Okami 2026-12-31 19:29 CST, PC build
/// §1310–§1321): nhentai Confirm answered "session is
/// incomplete" — sister §1325 PawPalz / §1327 Tumblr.
/// nhentai rides the custom saver (no session cookie
/// names), so a written jar/storage is the save.
void main() {
  final String desktop = File(
    'lib/identity/widget/desktop_session.dart',
  ).readAsStringSync();

  test('§1334 nhentai verdict is jar/storage written', () {
    expect(desktop, contains('§1334'));
    expect(desktop, contains('if (sessionCookieNames.isEmpty)'));
    expect(
      desktop,
      contains('cookies.values.any((value) => value.isNotEmpty)'),
    );
    // nhentai readiness/probe already wired (§1037).
    expect(desktop, contains('isNhentaiHost(widget.identity.host)'));
  });

  test('§1334 custom saver passes no cookie names', () {
    final int start = desktop.indexOf(
      'Future<bool> saveCustomHostDesktopWebSession',
    );
    expect(
      desktop.substring(start, start + 600),
      contains('sessionCookieNames: const {}'),
    );
  });

  test('§1334 own-session proofs stay untouched', () {
    expect(desktop, contains('furAffinityCaptureHasSession(cookies.keys)'));
    expect(desktop, contains('pixivFamilySaveVerdict('));
    expect(desktop, contains('sessionCookieNames.any('));
  });
}
