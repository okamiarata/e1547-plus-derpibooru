import 'dart:io';

import 'package:e1547/shared/data/pixiv.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1330 (Okami 2026-12-31 19:17 CST, PC build
/// §1310–§1321): «Tambien me da error al querer guardar
/// sesión en fanbox» — Confirm answered "session is
/// incomplete". Readiness judged the FANBOX service
/// (FANBOXSESSID + signed page), but the desktop saver
/// verdict judged the identity host: a FANBOX capture
/// on the Pixiv identity demanded a signed Pixiv
/// PHPSESSID, so a written jar reported unsaved.
void main() {
  test('§1330 verdict judges the captured service', () {
    // FANBOX capture carrying only its own cookie saves,
    // even with no/guest Pixiv PHPSESSID beside it.
    expect(
      pixivFamilySaveVerdict(service: 'fanbox', cookies: {'FANBOXSESSID': 'x'}),
      isTrue,
    );
    expect(
      pixivFamilySaveVerdict(
        service: 'fanbox',
        cookies: {'FANBOXSESSID': 'x', 'PHPSESSID': 'guest'},
      ),
      isTrue,
    );
    // A signed Pixiv cookie never proves FANBOX (§1303).
    expect(
      pixivFamilySaveVerdict(
        service: 'fanbox',
        cookies: {'PHPSESSID': '4242_token'},
      ),
      isFalse,
    );
    // Sisters: BOOTH plaza by prefix, Pixiv signed shape.
    expect(
      pixivFamilySaveVerdict(
        service: 'booth',
        cookies: {'_plaza_session_abc': 'x'},
      ),
      isTrue,
    );
    expect(
      pixivFamilySaveVerdict(service: 'booth', cookies: {'FANBOXSESSID': 'x'}),
      isFalse,
    );
    expect(
      pixivFamilySaveVerdict(
        service: 'pixiv',
        cookies: {'PHPSESSID': '4242_token'},
      ),
      isTrue,
    );
    expect(
      pixivFamilySaveVerdict(service: 'pixiv', cookies: {'FANBOXSESSID': 'x'}),
      isFalse,
    );
  });

  test('§1330 capture passes its service to the saver', () {
    final String desktop = File(
      'lib/identity/widget/desktop_session.dart',
    ).readAsStringSync();
    expect(desktop, contains('pixivFamilyService: _pixivService'));
    expect(desktop, contains('pixivFamilySaveVerdict('));
    expect(desktop, contains('pixivFamilyService ??'));
    // §1325 custom-saver verdict stays for non-family hosts.
    expect(desktop, contains('if (sessionCookieNames.isEmpty)'));
  });
}
