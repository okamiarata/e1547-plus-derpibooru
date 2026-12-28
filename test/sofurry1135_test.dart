import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1135 SoFurry PC usa captura desktop, no móvil', () {
    final String session = File(
      'lib/identity/widget/session.dart',
    ).readAsStringSync();
    final String desktop = File(
      'lib/identity/widget/desktop_session.dart',
    ).readAsStringSync();
    // Desktop route exists and is taken before the mobile
    // CookieCapturePage fallthrough (null platform on PC).
    expect(session, contains('SoFurryDesktopSessionCapturePage'));
    expect(
      session.indexOf('SoFurryDesktopSessionCapturePage'),
      lessThan(session.indexOf('return soFurryWebSessionCapturePage')),
    );
    // Sisters with the same fallthrough are routed too.
    for (final String host in [
      'isWildDreamHost',
      'isInkbunnyHost',
      'isWeasylHost',
      'isItchHost',
      'isFanboxHost',
    ]) {
      expect(session, contains(host));
    }
    // Section buttons go through the shared router.
    expect(
      session,
      isNot(contains('soFurryWebSessionCapturePage(context, shown)')),
    );
    expect(
      session,
      isNot(contains('itchWebSessionCapturePage(context, shown)')),
    );
    // Confirm stays manual/opaque wording on the desktop page.
    expect(desktop, contains('class SoFurryDesktopSessionCapturePage'));
    expect(desktop, contains('Nothing is '));
    expect(desktop, contains('saved automatically'));
  });
}
