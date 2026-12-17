import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/video.dart';

/// §620 (Okami, Android media controls 2026-12-16):
/// Lethargy showed --:-- / --:--, a dead progress bar,
/// grey prev/next and the downloader id in the title.
/// The app never gave the phone a timestamp: Dart sent
/// only title/artist/playing and Kotlin set
/// PLAYBACK_POSITION_UNKNOWN with no duration metadata.
void main() {
  tearDown(() {
    PlaylistPlayback.instance.clear();
    PlaylistPlayback.instance.mode = PlaylistPlaybackMode.off;
  });

  test('§620 payload: finite song carries real timestamps', () {
    const PlaylistItem song = PlaylistItem(
      id: 620,
      title: 'Lethargy [8GVLGEJmCaQ]',
      artist: 'some artist',
      mediaKind: PlaylistMediaKind.audio,
      sourceKind: PlaylistSourceKind.file,
      filePath: '/music/lethargy.mp3',
      coverPath: '/covers/lethargy.jpg',
    );
    final Map<String, Object?> payload = mediaSessionPayload(
      item: song,
      playing: true,
      buffering: false,
      position: const Duration(seconds: 42),
      duration: const Duration(minutes: 3, seconds: 5),
      rate: 1.25,
      hasPrevious: false,
      hasNext: false,
    );
    expect(payload['title'], 'Lethargy');
    expect(payload['artist'], 'some artist');
    expect(payload['album'], 'Local file');
    expect(payload['artwork'], '/covers/lethargy.jpg');
    expect(payload['positionMs'], 42000);
    expect(payload['durationMs'], 185000);
    expect(payload['rate'], 1.25);
    expect(payload['seekable'], isTrue);
    expect(payload['live'], isFalse);
    // Single item: prev/next honestly off, not greyed.
    expect(payload['hasPrevious'], isFalse);
    expect(payload['hasNext'], isFalse);
    // A real bracketed phrase is not an id and stays.
    expect(cleanMediaSessionTitle('Song [Live]'), 'Song [Live]');
  });

  test('§620 payload: live radio is honest, ICY split', () {
    const PlaylistItem radio = PlaylistItem(
      id: 621,
      title: 'Bronies Radio',
      mediaKind: PlaylistMediaKind.audio,
      sourceKind: PlaylistSourceKind.radio,
      url: 'https://example.net/stream.mp3',
    );
    final Map<String, Object?> payload = mediaSessionPayload(
      item: radio,
      playing: true,
      buffering: false,
      // mpv's buffered fragment must not become a track.
      position: const Duration(seconds: 20),
      duration: const Duration(seconds: 34),
      rate: 1,
      hasPrevious: false,
      hasNext: false,
      nowPlaying: 'Artist Name - Song Title',
    );
    expect(payload['title'], 'Song Title');
    expect(payload['artist'], 'Artist Name');
    expect(payload['album'], 'Bronies Radio');
    expect(payload['live'], isTrue);
    expect(payload['seekable'], isFalse);
    expect(payload['positionMs'], -1);
    expect(payload['durationMs'], -1);
  });

  testWidgets('§620 sync sends position/duration/queue, seek drift', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const PlaylistItem first = PlaylistItem(
      id: 622,
      title: 'Lethargy [8GVLGEJmCaQ]',
      artist: 'artist',
      mediaKind: PlaylistMediaKind.audio,
      sourceKind: PlaylistSourceKind.file,
      filePath: '/music/lethargy.mp3',
    );
    const PlaylistItem second = PlaylistItem(
      id: 623,
      title: 'Next song',
      mediaKind: PlaylistMediaKind.audio,
      sourceKind: PlaylistSourceKind.file,
      filePath: '/music/next.mp3',
    );
    PlaylistPlayback.instance.start(
      first,
      first.playableUrl,
      queue: const [first, second],
      queueIndex: 0,
    );
    final VideoService service = fakeVideoService();
    final List<Map<String, Object?>?> sent = [];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: ChangeNotifierProvider<VideoService>.value(
              value: service,
              child: PlaylistPlaybackBar(mediaSessionSender: sent.add),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final VideoPlayer player = service.getVideo(first.playableUrl);
    final FakePlatformPlayer platform = player.platform as FakePlatformPlayer;
    platform.setDuration(const Duration(minutes: 3));
    platform.setPosition(const Duration(seconds: 30));
    await player.play();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(sent, isNotEmpty);
    Map<String, Object?> last = sent.last!;
    expect(last['title'], 'Lethargy');
    expect(last['positionMs'], 30000);
    expect(last['durationMs'], 180000);
    expect(last['playing'], isTrue);
    expect(last['rate'], 1.0);
    expect(last['hasPrevious'], isTrue);
    expect(last['hasNext'], isTrue);

    // A seek (position jump) re-syncs the timestamp.
    platform.setPosition(const Duration(seconds: 90));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    last = sent.last!;
    expect(last['positionMs'], 90000);

    // Pause freezes the exact position with rate 0.
    await player.pause();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    last = sent.last!;
    expect(last['playing'], isFalse);
    expect(last['rate'], 0.0);
    expect(last['positionMs'], 90000);

    PlaylistPlayback.instance.clear();
    await tester.pump();
    expect(sent.last, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 26));
  });
}
