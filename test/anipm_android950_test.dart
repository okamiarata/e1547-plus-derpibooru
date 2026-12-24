import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// §950 (Okami 2026-12-24 09:59 CST Android:
/// «Anipm en android no quiere reproducir», black
/// detail then «The player did not start», log only
/// `AniPmIntegrated embed leg direct no-embed`):
/// the hidden-session legs were desktop-gated, but
/// Android mounts the same hidden WebView in
/// Streaming (§808) with a working fetcher/runner.
/// Direct Dart refused on the phone left no second
/// route. PC AniPM integrated stays as confirmed.
void main() {
  final String video = File('lib/shared/widget/video.dart').readAsStringSync();

  test('§950 AniPM hidden legs not desktop-gated', () {
    // Bootstrap/session hidden fetch leg.
    expect(video, contains('if (fetcher != null) {'));
    expect(
      video,
      isNot(contains('if (philomenaDesktopWebView && fetcher != null)')),
    );
    // Episode-page probe leg.
    expect(video, contains('if (embed == null) {'));
    expect(
      video,
      isNot(contains('if (embed == null && philomenaDesktopWebView)')),
    );
    // Embed-session hidden leg.
    expect(video, isNot(contains('if (!philomenaDesktopWebView || fetcher')));
    // Embed-page stream probe leg.
    expect(video, isNot(contains('stream == null && philomenaDesktopWebView')));
    // Primed retry names its own leg in the log.
    expect(video, contains("leg = 'direct-primed';"));
  });

  test('§950 bar title marquee single copy, no overlap', () {
    final String playlist = File(
      'lib/studio/widget/playlist.dart',
    ).readAsStringSync();
    final int start = playlist.indexOf('class _MarqueeTitle');
    final int end = playlist.indexOf(
      'final ValueNotifier<bool> playbackExpanded',
    );
    final String marquee = playlist.substring(start, end);
    // One Text copy only: no looping duplicate beside
    // the tail reading as two overlapping titles.
    expect('Text(widget.text'.allMatches(marquee).length, 1);
    expect(marquee, isNot(contains('offset + span')));
    expect(marquee, contains('ClipRect'));
    expect(marquee, contains('-phase * travel'));
  });
}
