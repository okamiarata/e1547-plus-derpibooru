import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/video.dart';

/// §602 (Okami, phone shot 2026-12-16): controls still
/// sat high under the artist with a big gap down to the
/// progress row — not middle height. Cause: §587 removed
/// only the bottom inset before VideoBar, whose own
/// SafeArea then added the status-bar (top) inset inside
/// the bar above the progress row, shrinking the
/// Expanded controls area. This test reproduces real
/// phone insets and measures the geometry.
void main() {
  tearDown(() {
    PlaylistPlayback.instance.clear();
    PlaylistPlayback.instance.mode = PlaylistPlaybackMode.off;
  });

  testWidgets('§602 controls midway title block to progress, phone insets', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const PlaylistItem video = PlaylistItem(
      id: 602,
      title: 'Juno helps Maxx fix his order',
      artist: 'junoandmaxx',
      mediaKind: PlaylistMediaKind.video,
      sourceKind: PlaylistSourceKind.link,
      url: 'https://example.net/juno-maxx.mp4',
    );
    PlaylistPlayback.instance.start(video, video.playableUrl);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          // Real phone: status bar + gesture bar insets.
          data: const MediaQueryData(
            size: Size(390, 844),
            padding: EdgeInsets.only(top: 47, bottom: 34),
          ),
          child: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: ChangeNotifierProvider<VideoService>.value(
                value: fakeVideoService(),
                child: const PlaylistPlaybackBar(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Full width, not a centered group (§587 kept).
    expect(
      tester.getCenter(find.byIcon(Icons.favorite_border)).dx,
      lessThan(390 * 0.2),
    );
    expect(
      tester.getCenter(find.byIcon(Icons.close)).dx,
      greaterThan(390 * 0.8),
    );

    final double titleY = tester
        .getCenter(find.text('Juno helps Maxx fix his order').first)
        .dy;
    final double artistBottom = tester
        .getBottomLeft(find.text('junoandmaxx'))
        .dy;
    final double controlsY = tester.getCenter(find.byIcon(Icons.play_arrow)).dy;
    final Finder slider = find.byType(Slider).first;
    final double sliderTop = tester.getTopLeft(slider).dy;
    final double sliderY = tester.getCenter(slider).dy;

    // Equidistant: gap artist→controls ≈ gap
    // controls→progress row, and controls near the
    // midpoint of title center and slider center.
    expect(controlsY - artistBottom, closeTo(sliderTop - controlsY, 6));
    expect(controlsY, closeTo((titleY + sliderY) / 2, 14));

    // Bar did not grow: title top to slider bottom stays
    // within the fixed 160dp bar (plus title padding).
    expect(
      tester.getBottomLeft(slider).dy -
          tester
              .getTopLeft(find.text('Juno helps Maxx fix his order').first)
              .dy,
      lessThanOrEqualTo(160),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 26));
  });
}
