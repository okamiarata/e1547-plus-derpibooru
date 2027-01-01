import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Okami 2027-01-01 09:20 CST PC, build
  // §1344–§1351: «En pc sigue reproduciendo mal
  // hanime», captura ventana fallback página
  // completa guest; log 09:21 failed-timeout
  // attempts=2 fallback-window. §1350 sonda
  // cálida ya compilada en esa build: no es
  // arreglo pendiente, es readiness sin cota.
  test('§1356 desktop readiness capped inside race', () {
    final String desktop = File(
      'lib/post/data/philomena_desktop.dart',
    ).readAsStringSync();
    final int wait = desktop.indexOf('static Future<bool> _waitForCsrf');
    final int end = desktop.indexOf('static Future<bool> _hasCsrf');
    final String leg = desktop.substring(wait, end);
    // Load phase 10 s, probe phase 20 s: readiness
    // can no longer burn 60 s before the probe.
    expect(leg, contains('for (var i = 0; i < 20; i++)'));
    expect(leg, contains('for (var i = 0; i < 40; i++)'));
    expect(leg, isNot(contains('i < 60')));
    // ReadyState guard either way: a blank
    // just-committed document never answers YES.
    expect(leg, contains("document.readyState === 'loading'"));
    // Standing warm attempt §1350 stays.
    expect(desktop, contains('reuseStandingPage && entry.ready'));
    // References untouched.
    expect(
      desktopIntegratedKind('https://www.twitch.tv/example'),
      DesktopIntegratedKind.twitch,
    );
    expect(
      desktopIntegratedKind('https://picarto.tv/example'),
      DesktopIntegratedKind.picarto,
    );
    expect(
      desktopIntegratedKind('https://hanime.tv/videos/hentai/example'),
      DesktopIntegratedKind.hanime,
    );
  });
}
