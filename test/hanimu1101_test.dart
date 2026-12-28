import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// §1101 Hanimu expanded/fullscreen with no way back
/// (Okami 2026-12-27 02:21 CST PC: «No aparece boton
/// para regresar o salir de pantalla completa»): the
/// embed expanded page floated its Figma title bar
/// (minimize + X) as an overlay over the stage and
/// hid it with the fullscreen interface count, while
/// the playback bar suppressed its own flechita/X
/// trusting the page to carry them (§1058). On the
/// desktop inline WebView texture no exit painted
/// and mouse move revealed nothing. The title bar
/// now sits in flow above the stage, always painted,
/// never over the video rectangle, with onReveal
/// releasing any stale interface hold and Esc
/// minimizing (§912).
void main() {
  test('§1101 embed expanded title bar always in flow', () {
    final String playlist = File(
      'lib/studio/widget/playlist.dart',
    ).readAsStringSync();
    final int start = playlist.indexOf(
      'if (isEmbedPlayerUrl(widget.playerKey)) {',
    );
    expect(start, greaterThanOrEqualTo(0));
    final int end = playlist.indexOf(
      'final VideoPlayer? player = _player();',
      start,
    );
    expect(end, greaterThan(start));
    final String branch = playlist.substring(start, end);
    // Exit chrome in flow above the stage, not an
    // overlay the inline texture can cover.
    expect(branch, contains('body: Column('));
    expect(
      branch.indexOf('_titleBar(item)'),
      lessThan(branch.indexOf('EmbeddedPagePlayer(')),
    );
    expect(branch, isNot(contains('Positioned(')));
    // Never hidden with the interface count: an embed
    // keeps its exit visible (§698).
    expect(branch, isNot(contains('fullscreenMenuHiddenCount')));
    // Mouse move/wheel reveals, Esc minimizes.
    // §1102 supersedes the release-only reveal: it
    // also reschedules the inactivity hide of the
    // bottom controls (title bar still always here).
    // §1129: both through _revealInterface (release +
    // reschedule behind the post-hide echo guard).
    expect(branch, contains('onReveal: _revealInterface,'));
    expect(branch, contains('onFillActivity: _revealInterface,'));
    expect(branch, contains('onExit: _minimize'));
  });
}
