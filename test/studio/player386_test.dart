import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/harness.dart';
import '../_support/video.dart';

/// §386 grey player over the menu: the playback bar steps
/// aside while the menu/drawer is open (menu always above
/// the player, playback continues) and a zero-duration
/// stream never grey-screens it.
void main() {
  setUpAll(initializeTestApp);
  tearDown(() {
    PlaylistPlayback.instance.clear();
    drawerExpandedSwitch.value = false;
  });

  testWidgets('§386 bar hides while menu open, returns after', (tester) async {
    const item = PlaylistItem(
      id: 386,
      title: 'Grey song',
      mediaKind: PlaylistMediaKind.audio,
      sourceKind: PlaylistSourceKind.link,
      url: 'https://example.com/song.mp3',
    );
    PlaylistPlayback.instance.start(item, item.playableUrl);
    await tester.pumpWidget(
      MaterialApp(
        home: ChangeNotifierProvider<VideoService>.value(
          value: fakeVideoService(),
          child: const Scaffold(
            body: Stack(
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: PlaylistPlaybackBar(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Grey song'), findsOneWidget);

    // Menu opens: player steps aside, menu stays usable.
    drawerExpandedSwitch.value = true;
    await tester.pump();
    expect(find.text('Grey song'), findsNothing);
    expect(PlaylistPlayback.instance.item, isNotNull);

    drawerExpandedSwitch.value = false;
    await tester.pump();
    expect(find.text('Grey song'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // §404 load watchdog (25s) must not leak past the test.
    await tester.pump(const Duration(seconds: 26));
    expect(tester.takeException(), isNull);
  });
}
