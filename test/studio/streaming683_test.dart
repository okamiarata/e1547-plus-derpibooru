import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // §683 (Okami 2026-12-18): Streaming cards were
  // missing a Watch Later button — it hid behind the
  // bookmark tooltip and the ⋮ menu. Like, bookmark,
  // Watch Later (clock, VOD only) and menu now sit
  // together on the card; bookmark sends to the
  // personal folder, live bookmark subscribes locally.
  test('§683 Streaming card has Watch Later beside like/bookmark/menu', () {
    final String widget = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    expect(widget, contains('Icons.watch_later_outlined'));
    expect(widget, contains("tooltip: context.tr('Watch Later')"));
    expect(widget, contains('_save(entry, watchLater: true)'));
    expect(widget, contains('_save(entry, watchLater: false)'));
    expect(widget, contains('Icons.bookmark_border'));
    expect(widget, contains('Icons.favorite_border'));
  });

  // §683 (Okami 2026-12-18): Twitch live embed did not
  // play natively — the embed URL was handed to the
  // native bar player as a streaming URL. Embed/page
  // players belong to the viewer's embedded WebView;
  // direct HLS (Picarto) stays native.
  test('§683 embed players are not native-bar media', () {
    PlaylistItem streaming(String url) => PlaylistItem(
      title: 'Live',
      mediaKind: PlaylistMediaKind.video,
      sourceKind: PlaylistSourceKind.streaming,
      url: url,
    );
    for (final String url in [
      'https://player.twitch.tv/?channel=someone&parent=net.e1547',
      'https://www.twitch.tv/someone',
      'https://player.kick.com/someone',
      'https://kick.com/someone',
      'https://www.youtube.com/watch?v=abc123',
      'https://picarto.tv/streampopout/someone/public',
    ]) {
      expect(isEmbedPlayerUrl(url), isTrue, reason: url);
      expect(
        playlistItemDirectlyPlayable(streaming(url)),
        isFalse,
        reason: url,
      );
    }
    const String hls = 'https://example.com/live/index.m3u8';
    expect(isEmbedPlayerUrl(hls), isFalse);
    expect(playlistItemDirectlyPlayable(streaming(hls)), isTrue);
  });
}
