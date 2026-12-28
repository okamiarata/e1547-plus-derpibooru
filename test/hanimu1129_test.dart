import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// §1129 Hanimu inactivity: video grew but controls
/// never hid (Okami 2026-12-28 10:43 CST PC
/// expandido: «Con inactividad el video si se
/// agranda pero los controles no se esconden»).
/// §1102's hide fired (reserve lifted, video grew)
/// but growing under a stationary PC cursor shifts
/// the stage layout and the hover that shift
/// synthesizes revealed the bottom interface again
/// at once — hide/grow/reveal loop, controls back
/// over the grown video. Reveal now needs a real
/// mouse move: hover at the same position is
/// ignored in the shared exit scope and the embed
/// stage, and a reveal landing right after the
/// hide is treated as its echo. Pause still never
/// hides; §1101 title/exit above stays.
void main() {
  test('§1129 post-hide echo reveal is ignored', () {
    final String playlist = File(
      'lib/studio/widget/playlist.dart',
    ).readAsStringSync();
    expect(playlist, contains('DateTime? _interfaceHiddenAt;'));
    expect(playlist, contains('_interfaceHiddenAt = DateTime.now();'));
    final int start = playlist.indexOf('void _revealInterface() {');
    expect(start, greaterThanOrEqualTo(0));
    final String body = playlist.substring(start, start + 700);
    expect(body, contains('fullscreenMenuHiddenCount.value > 0'));
    expect(body, contains('Duration(milliseconds: 800)'));
    expect(body, contains('_menuHide.release();'));
    expect(body, contains('_scheduleHide();'));
    // Both embed reveal paths go through the guard.
    expect(playlist, contains('onReveal: _revealInterface,'));
    expect(playlist, contains('onFillActivity: _revealInterface,'));
    // §1102 timer/pause rule untouched.
    expect(playlist, contains('!session.embedPaused'));
    expect(playlist, contains('Timer(const Duration(seconds: 3)'));
  });

  test('§1129 hover reveal needs a real move', () {
    final String navigation = File(
      'lib/shared/widget/navigation.dart',
    ).readAsStringSync();
    expect(navigation, contains('Offset? _lastHoverPosition;'));
    expect(
      navigation,
      contains('if (event.position == _lastHoverPosition) return;'),
    );
    // Wheel reveal and Esc exit untouched.
    expect(navigation, contains('event is PointerScrollEvent'));
    expect(navigation, contains('LogicalKeyboardKey.escape'));

    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('Offset? _lastFillHoverPosition;'));
    expect(
      video,
      contains('if (event.position == _lastFillHoverPosition)'),
    );
    // Tap still reveals immediately.
    expect(video, contains('onPointerDown: (_) {'));
    // §1102 row fade + reserve lift untouched.
    expect(video, contains('opacity: hidden > 0 ? 0 : 1'));
    expect(video, contains('widget.fillBottomInset + 52'));
  });
}
