import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1057 (Okami 2026-12-25 22:24 CST Android expandido):
/// «La barra de reproduccion de abajo sigue mostrando
/// un blur diferente que el del fondo en vez de usar
/// el mismo». §987 painted a second blur copy inside
/// the bar, cropped to the bar box at 0.6 opacity.
/// Now the reserve lifts while expanded so the
/// stage's one general blur (§951) runs behind the
/// transparent bar.
void main() {
  testWidgets('§1057 expanded stage runs behind the bar, no reserve', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() {
      playbackBarHeight.value = 0;
      playbackStageExpanded.value = false;
    });
    playbackBarHeight.value = 112;
    await tester.pumpWidget(
      const MaterialApp(home: PlaybackShellPadding(child: SizedBox.expand())),
    );
    await tester.pump();
    // Collapsed: content ends above the bar (§615/§971).
    expect(tester.getSize(find.byType(SizedBox).first).height, 688);
    // Expanded: one blur full height behind the bar.
    playbackStageExpanded.value = true;
    await tester.pump();
    expect(tester.getSize(find.byType(SizedBox).first).height, 800);
    // Minimize restores the reserve.
    playbackStageExpanded.value = false;
    await tester.pump();
    expect(tester.getSize(find.byType(SizedBox).first).height, 688);
  });

  test('§1057 bar paints no blur copy; stage blur behind it', () {
    final String playlist = File(
      'lib/studio/widget/playlist.dart',
    ).readAsStringSync();
    expect(playlist.contains('playback-bar-expanded-blur'), isFalse);
    expect(playlist.contains('playbackStageExpanded.value'), isTrue);
    final String navigation = File(
      'lib/shared/widget/navigation.dart',
    ).readAsStringSync();
    // Both reserve sites lift while expanded.
    expect('playbackStageExpanded.value'.allMatches(navigation).length, 2);
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    // Integrated fill: frame inset, blur full (§1057).
    expect(
      video.contains('showIntegrated ? 0 : widget.fillBottomInset'),
      isTrue,
    );
  });
}
