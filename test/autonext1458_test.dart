import 'dart:io';
import 'dart:math';

import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1458 (Okami 2027-01-02 10:14 CST): «cuando se
/// termina de reproducir una cancion deberia
/// reproducirse la siguiente, a menos que se active
/// el bucle» — Pony.fm opened a lone track with no
/// queue, so playback stopped at the end.
void main() {
  PlaylistItem song(int id, {List<String> tags = const []}) => PlaylistItem(
    id: id,
    title: 'Song $id',
    mediaKind: PlaylistMediaKind.audio,
    sourceKind: PlaylistSourceKind.streaming,
    artist: 'An Artist',
    sourceHost: 'pony.fm',
    url: 'https://pony.fm/t$id/stream.opus',
    tags: tags,
  );

  test('§1458 visible list queues same-kind direct songs only', () {
    final PlaylistItem tapped = song(2);
    final built = visiblePlaybackQueue([
      song(1),
      tapped,
      const PlaylistItem(
        title: 'Album',
        mediaKind: PlaylistMediaKind.audio,
        sourceKind: PlaylistSourceKind.streaming,
        url: 'https://pony.fm/albums/1',
      ),
      const PlaylistItem(
        title: 'Clip',
        mediaKind: PlaylistMediaKind.video,
        sourceKind: PlaylistSourceKind.streaming,
        url: 'https://pony.fm/clip.mp4',
      ),
      song(3, tags: const ['live']),
      song(4),
    ], tapped);
    expect(built.index, 1);
    expect(built.queue.map((item) => item.id), [1, 2, 4]);
    // A lone song honestly has no queue to advance in.
    expect(visiblePlaybackQueue([tapped], tapped).queue, isEmpty);
  });

  test('§1458 completion advances next unless loop', () {
    final PlaylistPlayback playback = PlaylistPlayback();
    addTearDown(playback.dispose);
    playback.start(
      song(1),
      song(1).playableUrl,
      queue: [song(1), song(2), song(3)],
      queueIndex: 0,
    );
    playback.mode = PlaylistPlaybackMode.off;
    expect(playback.completionIndex(), 1);
    playback.queueIndex = 2;
    // End of list, no loop: stop, never wrap.
    expect(playback.completionIndex(), isNull);
    playback.mode = PlaylistPlaybackMode.repeatAll;
    expect(playback.completionIndex(), 0);
    playback.mode = PlaylistPlaybackMode.repeatOne;
    expect(playback.completionIndex(), isNull);
    playback.mode = PlaylistPlaybackMode.off;
    playback.shuffle = true;
    for (int i = 0; i < 20; i++) {
      final int? next = playback.completionIndex(random: Random(i));
      expect(next, isNotNull);
      expect(next, isNot(2));
    }
  });

  test('§1458 completion is claimed once per track', () {
    final PlaylistPlayback playback = PlaylistPlayback();
    addTearDown(playback.dispose);
    playback.start(
      song(1),
      song(1).playableUrl,
      queue: [song(1), song(2)],
      queueIndex: 0,
    );
    expect(playback.claimCompletion(), isTrue);
    // Bar rebuilds while completed stays true must not
    // skip the next track too.
    expect(playback.claimCompletion(), isFalse);
    playback.start(
      song(2),
      song(2).playableUrl,
      queue: [song(1), song(2)],
      queueIndex: 1,
    );
    expect(playback.claimCompletion(), isTrue);
    // Live/radio never auto-advances.
    playback.start(
      song(3, tags: const ['live']),
      song(3).playableUrl,
      queue: [song(3), song(4)],
      queueIndex: 0,
    );
    expect(playback.claimCompletion(), isFalse);
  });

  test('§1458 source list opens with its visible queue', () {
    final String source = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    expect(source, contains('visiblePlaybackQueue(['));
    expect(source, contains('queue: built.queue'));
    expect(source, contains('queueIndex: built.index'));
    expect(source, contains('_play(entry, visible: entries)'));
    final String playlist = File(
      'lib/studio/widget/playlist.dart',
    ).readAsStringSync();
    expect(playlist, contains('claimCompletion()'));
    expect(playlist, contains('autoAdvance: true'));
  });
}
