import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// §1325 enmienda log (Okami 2026-12-31 18:59 CST, PC
/// build §1310–§1321): SessionSave outcome=not-saved
/// repetido con 9–10 cookies en página (token y
/// refreshToken presentes, nombres solo), SessionDetect
/// ready stored=present seeded=true, y PawPalzFeed
/// hidden empty status=200 token=present seeded=9.
/// El jar SÍ estaba escrito/guardado; el veredicto del
/// saver era el falso, no la sesión.
void main() {
  final String desktop = File(
    'lib/identity/widget/desktop_session.dart',
  ).readAsStringSync();

  test('§1325 log: written jar verdict saved, page closes', () {
    // Custom saver (no cookie names) verdict = jar/storage.
    expect(desktop, contains('if (sessionCookieNames.isEmpty)'));
    expect(
      desktop,
      contains('return cookies.values.any((value) => value.isNotEmpty)'),
    );
    // not-saved keeps page open with notice (§1314) —
    // with the verdict fixed it no longer loops on a
    // signed-in PawPalz page.
    expect(desktop, contains("outcome=\${saved ? 'saved' : 'not-saved'}"));
    expect(desktop, contains('Nothing was saved'));
  });

  test('§1325 log: stored session never deleted on save', () {
    // Saver merges into stored headers and replaces;
    // no delete of the stored identity on this path.
    final int start = desktop.indexOf('Future<bool> saveDesktopWebSession');
    // §1327: clamp — the saver sits near EOF and the
    // fixed window overran it once comments grew.
    final int end = start + 9000 > desktop.length
        ? desktop.length
        : start + 9000;
    final String saver = desktop.substring(start, end);
    expect(saver, contains('client.replace(stored.copyWith(headers: headers))'));
    expect(saver, isNot(contains('client.delete')));
  });
}
