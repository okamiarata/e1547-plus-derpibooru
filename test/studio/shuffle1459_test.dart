import 'dart:math';

import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1459 (Okami 2027-01-02 10:14 CST): «tambien debe
/// haber boton de random» — shuffle is its own toggle,
/// independent of repeat; repeat-one still wins.
void main() {
  PlaylistItem song(int id) => PlaylistItem(
    id: id,
    title: 'Song $id',
    mediaKind: PlaylistMediaKind.audio,
    sourceKind: PlaylistSourceKind.link,
    url: 'https://example.net/song$id.mp3',
  );

  tearDown(() {
    PlaylistPlayback.instance.clear();
    PlaylistPlayback.instance.mode = PlaylistPlaybackMode.off;
    PlaylistPlayback.instance.shuffle = false;
  });

  test('§1459 shuffle toggles apart from repeat', () {
    final PlaylistPlayback playback = PlaylistPlayback.instance;
    playback.start(
      song(1),
      'k1',
      queue: [song(1), song(2), song(3)],
      queueIndex: 0,
    );
    expect(playback.shuffleOn, isFalse);
    expect(playback.completionIndex(), 1);
    playback.toggleShuffle();
    expect(playback.shuffleOn, isTrue);
    for (int i = 0; i < 20; i++) {
      final int? next = playback.completionIndex(random: Random(i));
      expect(next, isNotNull);
      expect(next, isNot(0));
    }
    // Repeat cycle no longer hides shuffle.
    playback.cycleMode();
    expect(playback.mode, PlaylistPlaybackMode.repeatAll);
    expect(playback.shuffleOn, isTrue);
    playback.cycleMode();
    expect(playback.mode, PlaylistPlaybackMode.repeatOne);
    expect(playback.completionIndex(), isNull);
    playback.toggleShuffle();
    expect(playback.shuffleOn, isFalse);
  });
}
