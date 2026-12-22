import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:e1547/studio/data/playlist.dart';
import 'package:flutter_test/flutter_test.dart';

/// §784 (Okami 2026-12-20 01:08 CST): AniPM player
/// still «The player did not start» (§748 did not
/// resolve it on device) and a non-live episode
/// carried streaming/live/video tags. The player
/// WebView ran under AppInfo's non-browser agent;
/// isLive treated every extensionless Streaming URL
/// as a live stream.
void main() {
  PlaylistItem item(String url, {List<String> tags = const ['streaming']}) =>
      PlaylistItem(
        title: 'Beastars — Episode 1',
        mediaKind: PlaylistMediaKind.video,
        sourceKind: PlaylistSourceKind.streaming,
        url: url,
        tags: tags,
      );

  test('§784 AniPM episode is not live', () {
    expect(
      item('https://anipm.pk/anime/beastars-1544-mncqeq?ep=abc').isLive,
      isFalse,
    );
    expect(item('https://www.youtube.com/watch?v=abc').isLive, isFalse);
    // Real lives keep LIVE.
    expect(
      item(
        'https://player.twitch.tv/?channel=x',
        tags: const ['streaming', 'live'],
      ).isLive,
      isTrue,
    );
    expect(item('https://example.com/live/index.m3u8').isLive, isTrue);
  });

  test('§784 player WebView uses a browser agent', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('Chrome/131.0 Mobile Safari/537.36'));
    expect(video, isNot(contains('setUserAgent(AppInfo.instance.userAgent)')));
  });

  test('§784 isolation nudges playback, never ads', () {
    final String js = episodePlayerIsolationJs(
      'https://anipm.pk/anime/beastars-1544-mncqeq?ep=abc',
    )!;
    // §882: AniPM keeps its page; no isolation nudge
    // hides the site play surface.
    expect(js, contains('__fluffyAniPm'));
    expect(js, contains('scrollIntoView'));
    expect(js, contains('window.open = function(){ return null; }'));
  });
}
