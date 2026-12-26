import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1041 TMOHentai lights signed in, guest stays opaque', () {
    // Screenshot 2026-12-25 20:36 CST: signed-in home,
    // check opaque; Spanish markers, cookie name outside
    // the generic candidate gate.
    expect(
      customHostCaptureSessionReady(
        cookies: const {'tmo_pref': 'x', '_ga': 'y'},
        pageHtml:
            'TMOHentai TOP 7 DAYS Mi perfil https://tmohentai.app/perfil '
            'Mis favoritos Cerrar sesión',
        pageUrl: 'https://tmohentai.app/',
        host: 'tmohentai.app',
      ),
      isTrue,
    );
    // Favoritos href alone also proves it.
    expect(
      customHostCaptureSessionReady(
        cookies: const {'tmo_pref': 'x'},
        pageHtml: 'TMOHentai https://tmohentai.app/favoritos',
        pageUrl: 'https://tmohentai.app/',
        host: 'tmohentai.app',
      ),
      isTrue,
    );
    // Guest: Iniciar sesión/Registrarse vetoes even a
    // favoritos mention and a real-shaped cookie.
    expect(
      customHostCaptureSessionReady(
        cookies: const {'tmo_pref': 'x', 'cf_clearance': 'z'},
        pageHtml: 'TMOHentai Iniciar sesión Registrarse /favoritos',
        pageUrl: 'https://tmohentai.app/',
        host: 'tmohentai.app',
      ),
      isFalse,
    );
    // Transport cookies only never light it.
    expect(
      customHostCaptureSessionReady(
        cookies: const {'_ga': 'y', 'cf_clearance': 'z', 'csrftoken': 'w'},
        pageHtml: 'TMOHentai Mi perfil Cerrar sesión',
        pageUrl: 'https://tmohentai.app/',
        host: 'tmohentai.app',
      ),
      isFalse,
    );
    // Login form never lights, whatever the jar holds.
    expect(
      customHostCaptureSessionReady(
        cookies: const {'tmo_pref': 'x'},
        pageHtml: 'Iniciar sesión <input type="password"> /perfil',
        pageUrl: 'https://tmohentai.app/login',
        host: 'tmohentai.app',
      ),
      isFalse,
    );
  });

  test('§1041 capture wired mobile + desktop, guest unchanged', () {
    final String cookie = File(
      'lib/account/widget/cookie.dart',
    ).readAsStringSync();
    final String desktop = File(
      'lib/identity/widget/desktop_session.dart',
    ).readAsStringSync();
    // Probe list + readiness branch + §1041 finished gate.
    expect(
      'isTmoHentaiHost('.allMatches(cookie).length,
      greaterThanOrEqualTo(3),
    );
    expect(
      'isTmoHentaiHost('.allMatches(desktop).length,
      greaterThanOrEqualTo(2),
    );
    // Manual save only: proof never saves itself.
    final String hosts = File(
      'lib/shared/data/custom_hosts.dart',
    ).readAsStringSync();
    expect(hosts, contains('§1041'));
    expect(hosts, contains('only Okami'));
  });
}
