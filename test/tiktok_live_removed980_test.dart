import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§980 TikTok Live preset removed everywhere, Video stays', () {
    final live = streamingPresets.where((p) => p.name == 'TikTok Live');
    expect(live, isNotEmpty);
    for (final preset in live) {
      expect(tiktokLivePresetRemoved(preset), isTrue);
    }
    final video = streamingPresets.where((p) => p.name == 'TikTok Video');
    expect(video.length, 2);
    for (final preset in video) {
      expect(tiktokLivePresetRemoved(preset), isFalse);
      // §970 unchanged: desktop only.
      expect(tiktokVideoPresetRemoved(preset, desktop: true), isTrue);
      expect(tiktokVideoPresetRemoved(preset, desktop: false), isFalse);
    }
  });

  test('§980 saved TikTok Live hidden, Video Android stays', () {
    final live = StreamingSource(
      name: 'TikTok Live',
      kind: StreamingSourceKind.tiktok,
      baseUrl: 'https://www.tiktok.com/live',
    );
    final liveLegacy = StreamingSource(
      name: 'Mi live',
      kind: StreamingSourceKind.tiktok,
      baseUrl: 'https://www.tiktok.com/live/room',
    );
    final video = StreamingSource(
      name: 'TikTok Video',
      kind: StreamingSourceKind.tiktok,
      baseUrl: 'https://www.tiktok.com/foryou',
    );
    expect(tiktokLiveSourceRemoved(live), isTrue);
    expect(tiktokLiveSourceRemoved(liveLegacy), isTrue);
    expect(tiktokLiveSourceRemoved(video), isFalse);
    expect(tiktokVideoSourceRemoved(video, desktop: false), isFalse);
  });

  test('§980 home source never restores a removed Live row', () {
    final live = StreamingSource(
      id: 7,
      name: 'TikTok Live',
      kind: StreamingSourceKind.tiktok,
      baseUrl: 'https://www.tiktok.com/live',
      categoryOverride: MultimediaSourceCategory.streaming,
    );
    final video = StreamingSource(
      id: 8,
      name: 'TikTok Video',
      kind: StreamingSourceKind.tiktok,
      baseUrl: 'https://www.tiktok.com/foryou',
      categoryOverride: MultimediaSourceCategory.streaming,
    );
    // all() hides Live, so home receives only Video even
    // when the remembered row was the Live one.
    final visible = [
      for (final s in [live, video])
        if (!tiktokLiveSourceRemoved(s)) s,
    ];
    final home = streamingHomeSource(
      visible,
      streamingActiveSourceRow(live),
      hideNsfw: false,
    );
    expect(home?.name, 'TikTok Video');
  });
}
