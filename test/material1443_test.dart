import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// §1443 (Okami 2027-01-02 01:57 CST, Android log):
// Flutter uncaught null check in Material.of <-
// InkResponse splash, after radio expand/minimize.
// The modal overlay flechita/X row is a sibling of the
// playback bar, outside its Material; bare InkWells in
// the shared video bar/volume control had the same
// hole on shell/stage overlays.
void main() {
  testWidgets('volume InkWell taps with no Material ancestor', (tester) async {
    final service = VideoService();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: ChangeNotifierProvider<VideoService>.value(
            value: service,
            child: const Align(
              alignment: Alignment.topLeft,
              child: VideoServiceVolumeControl(),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(VideoServiceVolumeControl));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(service.muteVideos, isTrue);
  });

  test('overlay flechita/X and VideoBar bring their Material', () {
    final playlist = File('lib/studio/widget/playlist.dart').readAsStringSync();
    final overlay = playlist.substring(playlist.indexOf('if (modalMenus > 0)'));
    expect(
      overlay.indexOf('MaterialType.transparency'),
      lessThan(overlay.indexOf('Icons.keyboard_arrow_down')),
    );
    final video = File('lib/shared/widget/video.dart').readAsStringSync();
    expect(video, contains('§1443: the bar'));
    expect(video, contains('§1443: bare InkWell'));
  });
}
