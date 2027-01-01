import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// §1335 (Okami 2026-12-31 19:32 CST): «por que el webview
/// integrado aparece en los logs como philomenadesktopweb si la
/// app se llama fluffyhoofs». The hidden-web executor was born
/// for Philomena writes and reused for every source; its logger
/// kept the Philomena name on all sources' lines.
void main() {
  final String desktop = File(
    'lib/post/data/philomena_desktop.dart',
  ).readAsStringSync();
  final String mobile = File(
    'lib/post/data/philomena_web.dart',
  ).readAsStringSync();
  final String client = File('lib/post/data/client.dart').readAsStringSync();

  test('§1335 generic hidden-web loggers name FluffyHoofs', () {
    expect(desktop, contains("Logger('FluffyHoofsDesktopWeb')"));
    expect(desktop, isNot(contains("Logger('PhilomenaDesktopWeb')")));
    expect(mobile, contains("Logger('FluffyHoofsWeb')"));
    expect(mobile, isNot(contains("Logger('PhilomenaWeb')")));
    // The leg message itself is unchanged, only the logger name.
    expect(desktop, contains("'Hidden web session leg'"));
  });

  test('§1335 real Philomena source loggers stay', () {
    expect(client, contains("Logger('PhilomenaLike')"));
    expect(client, contains("Logger('Philomena')"));
  });
}
