import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

import '../_support/harness.dart';
import '../_support/video.dart';

/// §438: radio played a short buffered fragment in a loop
/// (Bronies 0:34, PonyvilleFM 0:17) instead of the live
/// stream continuously. Live players never loop, reconnect
/// at the live edge when the stream ends, and the bar
/// shows LIVE with no seek into the fragment.
void main() {
  setUpAll(initializeTestApp);
  tearDown(() => PlaylistPlayback.instance.clear());

  const item = PlaylistItem(
    id: 438,
    title: 'Bronies Radio',
    mediaKind: PlaylistMediaKind.audio,
    sourceKind: PlaylistSourceKind.radio,
    artist: 'rosetta.shoutca.st',
    sourceHost: 'rosetta.shoutca.st',
    url: 'https://dj.bronyradio.com/streamhq.mp3',
  );

  testWidgets('§438 live radio never loops and reconnects', (tester) async {
    final VideoService service = fakeVideoService();
    final VideoPlayer player = service.getVideo(item.playableUrl, live: true);
    final FakePlatformPlayer platform = player.platform! as FakePlatformPlayer;
    await tester.pump();
    expect(player.isLive, isTrue);
    expect(platform.playlistMode, PlaylistMode.none);
    expect(platform.openCount, 1);

    await player.play();
    // The stream ends at its buffered fragment length:
    // reconnect at the live edge, do not loop or stop.
    player.debugSimulateCompleted();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(platform.openCount, 2);
    expect(player.state.playing, isTrue);

    // Paused by the user: an ended stream stays ended.
    await player.pause();
    player.debugSimulateCompleted();
    await tester.pump(const Duration(seconds: 2));
    expect(platform.openCount, 2);
    await tester.pump(const Duration(seconds: 26));
  });

  testWidgets('§438 bar shows LIVE, no fragment seek', (tester) async {
    final VideoService service = fakeVideoService();
    PlaylistPlayback.instance.start(item, item.playableUrl);
    service.getVideo(item.playableUrl, live: true);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChangeNotifierProvider<VideoService>.value(
            value: service,
            child: const PlaylistPlaybackBar(),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('LIVE'), findsOneWidget);
    final Slider slider = tester.widget(find.byType(Slider));
    expect(slider.onChanged, isNull);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 26));
  });
}
