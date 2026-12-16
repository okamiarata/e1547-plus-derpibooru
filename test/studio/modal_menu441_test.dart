import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/harness.dart';
import '../_support/video.dart';

/// §441 menus always above content/player: any modal menu
/// (sources sheet, dialog, popup) hides the playback bar
/// while open, playback continues underneath.
void main() {
  setUpAll(initializeTestApp);
  tearDown(() {
    PlaylistPlayback.instance.clear();
    modalMenuCount.value = 0;
  });

  testWidgets('§441 bottom sheet and dialog hide the bar', (tester) async {
    const PlaylistItem item = PlaylistItem(
      id: 441,
      title: 'A Song',
      mediaKind: PlaylistMediaKind.audio,
      sourceKind: PlaylistSourceKind.link,
      artist: 'An Artist',
      url: 'https://example.net/song.mp3',
    );
    PlaylistPlayback.instance.start(item, item.playableUrl);
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [ModalMenuObserver()],
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                ElevatedButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    builder: (_) => const Text('Sources menu'),
                  ),
                  child: const Text('Open sources'),
                ),
                ElevatedButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const AlertDialog(title: Text('Dialog')),
                  ),
                  child: const Text('Open dialog'),
                ),
                const Spacer(),
                ChangeNotifierProvider<VideoService>.value(
                  value: fakeVideoService(),
                  child: const PlaylistPlaybackBar(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('A Song'), findsOneWidget);

    await tester.tap(find.text('Open sources'));
    await tester.pumpAndSettle();
    expect(find.text('Sources menu'), findsOneWidget);
    expect(find.text('A Song'), findsNothing);
    expect(modalMenuCount.value, 1);

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('A Song'), findsOneWidget);
    expect(modalMenuCount.value, 0);

    await tester.tap(find.text('Open dialog'));
    await tester.pumpAndSettle();
    expect(find.text('Dialog'), findsOneWidget);
    expect(find.text('A Song'), findsNothing);

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('A Song'), findsOneWidget);
    await tester.pump(const Duration(seconds: 26));
  });
}
