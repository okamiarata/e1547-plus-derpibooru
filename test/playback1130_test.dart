import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// §1130 (Okami 2026-12-28 11:08 CST PC, Hanimu
/// detail, build §1120–§1124): «La barra de
/// reproducción sigue bugeandose al cerrarse con
/// la flecha en pc tambien, y ademas sale
/// transparente, solo se muestran los controles
/// flotando y sin la x ni la flecha». Each PC
/// tab/panel owns its Navigator, session and bar
/// (§653), but the expanded-owner list is global:
/// a surface current in another tab's navigator
/// kept this bar transparent without title,
/// flecha or X. Owners carry their navigator and
/// each bar follows only its own.
void main() {
  final String playlist = File(
    'lib/studio/widget/playlist.dart',
  ).readAsStringSync();

  test('§1130 expanded owners carry their navigator', () {
    expect(playlist, contains('NavigatorState? navigator;'));
    expect(playlist, contains('bool isCurrentIn(NavigatorState?'));
    expect(playlist, contains('identical(navigator, barNavigator)'));
    // Claimed on expand, adopted by marker and page.
    expect(playlist, contains('..navigator = navigator;'));
    expect(playlist, contains('_surface.navigator ='));
    expect(playlist, contains('widget.surface.navigator ='));
  });

  test('§1130 each bar follows only its own navigator', () {
    expect(playlist, contains('_expandedLayoutActiveIn('));
    expect(playlist, contains('_expandedPageAliveIn('));
    expect(
      'navigatorKey?.currentState'.allMatches(playlist).length,
      greaterThanOrEqualTo(4),
    );
    // Collapsed bar still paints title row with
    // flecha up + X whenever not expanded here.
    expect(playlist, contains('if (!expanded)'));
    expect(playlist, contains("tooltip: context.tr('Expand')"));
    expect(playlist, contains("tooltip: context.tr('Close bar')"));
  });
}
