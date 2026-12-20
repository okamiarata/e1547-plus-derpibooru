import 'package:e1547/shared/data/video_embed.dart';
import 'package:e1547/shared/widget/video.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// §790 (Okami 2026-12-20 01:24 CST): fullscreen embed
/// not centered after rotating — video stuck top-left
/// with black only on the right/bottom.
void main() {
  test('§790 fullscreen box is largest centered 16:9', () {
    // Landscape phone wider than 16:9: height-bound,
    // symmetric side bars when centered.
    expect(
      embeddedFullscreenBoxSize(const Size(2400, 1080)),
      const Size(1920, 1080),
    );
    // Exact 16:9 fills.
    expect(
      embeddedFullscreenBoxSize(const Size(1920, 1080)),
      const Size(1920, 1080),
    );
    // Taller than 16:9: width-bound.
    expect(
      embeddedFullscreenBoxSize(const Size(1080, 1080)),
      const Size(1080, 607.5),
    );
  });

  test('§790 isolation recenters on rotation', () {
    final String js = episodePlayerIsolationJs(
      'https://hanime.tv/videos/hentai/example-1',
    )!;
    expect(js, contains('orientationchange'));
    expect(js, contains('fullscreenchange'));
    expect(js, contains('justify-content:center'));
    expect(js, contains('object-fit:contain'));
    // Re-isolating on resize never re-nudges playback.
    expect(js, contains('__fluffyNudged'));
  });
}
