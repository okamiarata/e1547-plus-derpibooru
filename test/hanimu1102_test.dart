import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// §1102 Hanimu controls never hide, video never
/// grows (Okami 2026-12-27 02:22 CST PC: «Y los
/// controles no se esconden y el video no se agranda
/// despues de inactividad»). Two unconditional
/// keeps: the expanded page's inactivity timer
/// returned early for every embed (§698), so the
/// interface count never rose and the playback bar
/// stayed; and the Hanimu fill stage reserved bar +
/// controls height even when hidden (§1097), with
/// its controls row always painted. Hanimu is the
/// §698 exception (app controls below the video,
/// §1101 title/exit always in flow): the timer now
/// hides only the bottom interface while playing,
/// reveal (mouse/wheel/tap/hover) reschedules, the
/// controls row fades out with the count, and the
/// reserve lifts so the video grows into the bar
/// space (§1079). Other embeds keep §698.
void main() {
  test('§1102 expanded page schedules Hanimu hide', () {
    final String playlist = File(
      'lib/studio/widget/playlist.dart',
    ).readAsStringSync();
    final int start = playlist.indexOf('void _scheduleHide() {');
    expect(start, greaterThanOrEqualTo(0));
    final int end = playlist.indexOf('VideoPlayer? _player()', start);
    final String body = playlist.substring(start, end);
    expect(body, contains('isHanimuPlayerUrl(widget.playerKey)'));
    expect(
      body,
      contains('isEmbedPlayerUrl(widget.playerKey) && !hanimu'),
    );
    expect(body, contains('!session.embedPaused'));
    expect(body, contains('_menuHide.set(true)'));
    // Reveal reschedules, activity on the stage too
    // (§1129: through the post-hide echo guard).
    expect(playlist, contains('onFillActivity: _revealInterface,'));
  });

  test('§1102 stage reserve lifts and row hides', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('§1102'));
    expect(
      video,
      contains('hidden > 0\n                                    ? 0'),
    );
    expect(video, contains('widget.fillBottomInset + 52'));
    final int row = video.indexOf('child: _hanimuControls(context)');
    expect(row, greaterThanOrEqualTo(0));
    final String before = video.substring(row - 1200, row);
    expect(before, contains('AnimatedOpacity('));
    expect(before, contains('opacity: hidden > 0 ? 0 : 1'));
    expect(before, contains('ignoring: hidden > 0'));
    // Pointer activity reaches the owning page.
    expect(video, contains('widget.onFillActivity?.call()'));
  });
}
