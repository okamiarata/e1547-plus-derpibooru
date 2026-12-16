import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/video.dart';

/// §587 (Okami): "controles en medio" meant the middle of
/// the bar's HEIGHT, not its width/justification. §585
/// centered the controls as one narrow group; they spread
/// across the full width again and sit vertically midway
/// between the title and the progress line.
void main() {
  tearDown(() {
    PlaylistPlayback.instance.clear();
    PlaylistPlayback.instance.mode = PlaylistPlaybackMode.off;
  });

  testWidgets('§587 controls full width, middle of the height', (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const PlaylistItem song = PlaylistItem(
      id: 587,
      title: 'Lethargy',
      mediaKind: PlaylistMediaKind.audio,
      sourceKind: PlaylistSourceKind.link,
      url: 'https://example.net/lethargy.mp3',
    );
    PlaylistPlayback.instance.start(song, song.playableUrl);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: ChangeNotifierProvider<VideoService>.value(
              value: fakeVideoService(),
              child: const PlaylistPlaybackBar(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Full-width justification: first control near the
    // left edge, last near the right — not a centered
    // group in the middle of the width.
    final double likeX = tester
        .getCenter(find.byIcon(Icons.favorite_border))
        .dx;
    final double closeX = tester.getCenter(find.byIcon(Icons.close)).dx;
    expect(likeX, lessThan(800 * 0.2));
    expect(closeX, greaterThan(800 * 0.8));

    // Middle of the height: controls midway between the
    // title and the progress slider, below the title and
    // above the progress line (§522 kept).
    final double titleY = tester.getCenter(find.text('Lethargy')).dy;
    final double controlsY = tester.getCenter(find.byIcon(Icons.play_arrow)).dy;
    final double sliderY = tester.getCenter(find.byType(Slider).first).dy;
    expect(
      controlsY,
      greaterThan(tester.getBottomLeft(find.text('Lethargy')).dy),
    );
    expect(
      controlsY,
      lessThan(tester.getTopLeft(find.byType(Slider).first).dy),
    );
    expect(controlsY, closeTo((titleY + sliderY) / 2, 14));

    // The bar did not grow beyond its phone height
    // (title top to progress bottom; the overlay host
    // itself fills the screen).
    expect(
      tester.getBottomLeft(find.byType(Slider).first).dy -
          tester.getTopLeft(find.text('Lethargy')).dy,
      lessThanOrEqualTo(170),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 26));
  });
}
