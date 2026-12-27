import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// §1103 playback bar controls left floating over
/// the grid (Okami 2026-12-27 02:23 CST PC Hanimu:
/// «Los controles de la barra de reproducción se
/// quedaron flotando»): leaving fullscreen for the
/// grid kept the bar in its expanded layout —
/// transparent controls only, no title, no artwork
/// background — over the cards. The expanded token
/// stayed registered while its route sat covered
/// under the page on top, so playbackExpanded never
/// cleared (the §1058 heal only fires with no
/// owner). Covered now suspends the token in both
/// owners (detail marker + expanded page, the §910
/// covered rule); uncovered re-registers it, so the
/// bar over the grid collapses to title + flechita
/// + X and fullscreen reclaims its layout on return.
void main() {
  test('§1103 marker suspends token while covered', () {
    final String playlist = File(
      'lib/studio/widget/playlist.dart',
    ).readAsStringSync();
    final int start = playlist.indexOf(
      'class _PlaybackExpandedMarkerState',
    );
    expect(start, greaterThanOrEqualTo(0));
    final int end = playlist.indexOf(
      'void expandPlaybackFullscreen(',
      start,
    );
    final String body = playlist.substring(start, end);
    expect(body, contains('with DefaultRouteAware<PlaybackExpandedMarker>'));
    expect(body, contains('void didPushNext()'));
    expect(body, contains('_unregisterExpandedSurface(_surface)'));
    expect(body, contains('void didPopNext()'));
    expect(body, contains('_registerExpandedSurface(_surface)'));
    // First-frame registration must not resurrect a
    // token already suspended by an early cover.
    expect(body, contains('if (mounted && !_covered)'));
  });

  test('§1103 expanded page suspends token while covered', () {
    final String playlist = File(
      'lib/studio/widget/playlist.dart',
    ).readAsStringSync();
    final int start = playlist.indexOf(
      'class _PlaybackFullscreenPageState',
    );
    expect(start, greaterThanOrEqualTo(0));
    final int end = playlist.indexOf('void _scheduleHide()', start);
    final String body = playlist.substring(start, end);
    final int pushNext = body.indexOf('void didPushNext()');
    final int popNext = body.indexOf('void didPopNext()');
    expect(pushNext, greaterThanOrEqualTo(0));
    expect(popNext, greaterThan(pushNext));
    expect(
      body.substring(pushNext, popNext),
      contains('_unregisterExpandedSurface(widget.surface)'),
    );
    expect(
      body.substring(popNext),
      contains('_registerExpandedSurface(widget.surface)'),
    );
  });
}
