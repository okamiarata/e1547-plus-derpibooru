import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1136 itch.io PC usa captura desktop en toda ruta', () {
    final String navigation = File(
      'lib/app/data/navigation.dart',
    ).readAsStringSync();
    final String switcher = File(
      'lib/identity/widget/switcher.dart',
    ).readAsStringSync();
    final String session = File(
      'lib/identity/widget/session.dart',
    ).readAsStringSync();
    final String desktop = File(
      'lib/identity/widget/desktop_session.dart',
    ).readAsStringSync();
    // Follows Sign in goes through the shared router, never
    // the mobile CookieCapturePage (null platform on PC).
    expect(navigation, isNot(contains('itchWebSessionCapturePage(')));
    expect(navigation, contains('hostSessionCapturePage('));
    // Direct sign-in / auto-opener recognises itch.io (and
    // Danbooru sister) as website-session sources.
    expect(switcher, contains('isItchHost(identity.host)'));
    expect(switcher, contains('isDanbooruUploadHost(identity.host)'));
    // Router sends itch.io to desktop capture before mobile.
    expect(
      session.indexOf('isItchHost(identity.host)'),
      lessThan(session.indexOf('return itchWebSessionCapturePage')),
    );
    // Desktop capture opens the real itch.io login page and
    // Confirm stays manual/opaque until a real session.
    expect(desktop, contains('itchLoginUrl'));
    expect(desktop, contains('Nothing is '));
    expect(desktop, contains('saved automatically'));
  });
}
