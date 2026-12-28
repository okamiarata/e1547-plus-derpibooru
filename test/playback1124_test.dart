import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// §1124 playback bar loses flechita/X/title after
/// expand -> enroll (Okami 2026-12-28 00:59 CST
/// phone, HentaiLa detail): «La barra de
/// reproduccion sigue bugeandose al abrirla con la
/// flecha y enrollarla con la flecha, desaparece
/// los conttoles de la flecha, la x y el texto».
/// The bar stayed in its expanded layout over the
/// detail because a token whose route was no
/// longer current still counted as the Figma page
/// carrying minimize + X, and enroll only cleared
/// the flag in a post-frame heal. Tokens now carry
/// their route, the expanded layout and page-alive
/// check require a current route, register/
/// unregister pulse the flag so the bar repaints
/// who carries the buttons, enroll clears
/// synchronously, and a stranded flag no longer
/// blocks expanding again.
void main() {
  final String playlist = File(
    'lib/studio/widget/playlist.dart',
  ).readAsStringSync();

  test('§1124 token currency gates layout and page-alive', () {
    expect(playlist, contains('Route<dynamic>? route;'));
    expect(
      playlist,
      contains('bool get isCurrent => route == null || route!.isCurrent;'),
    );
    expect(playlist, contains('surface.isPage && surface.isCurrent'));
    expect(playlist, contains('bool get _expandedLayoutActive'));
    // Both owners name their route.
    expect(
      'route = ModalRoute.of(context)'.allMatches(playlist).length,
      greaterThanOrEqualTo(2),
    );
  });

  test('§1124 enroll restores collapsed bar synchronously', () {
    final int minimize = playlist.indexOf('void _minimize()');
    expect(minimize, greaterThanOrEqualTo(0));
    final String body = playlist.substring(minimize, minimize + 900);
    expect(body, contains('_unregisterExpandedSurface(widget.surface)'));
    expect(body, contains('playbackExpanded.value = false;'));
    expect(
      body.indexOf('playbackExpanded.value = false;'),
      lessThan(body.indexOf('Navigator.of(context).pop()')),
    );
  });

  test('§1124 bar recomputes layout, stranded flag can expand', () {
    expect(playlist, contains('expanded = _expandedLayoutActive;'));
    expect(
      playlist,
      contains('expandedBarButtons = expanded && !_expandedPageAlive;'),
    );
    expect(playlist, contains('void _pulsePlaybackExpanded()'));
    expect(
      playlist,
      contains('if (playbackExpanded.value && _expandedLayoutActive) return;'),
    );
  });
}
