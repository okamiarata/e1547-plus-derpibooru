import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('§615 shell ends above dynamic bar, no gap when closed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() => playbackBarHeight.value = 0);
    playbackBarHeight.value = 160;
    await tester.pumpWidget(
      MaterialApp(
        home: Stack(
          children: [
            PlaybackShellPadding(
              child: Scaffold(
                body: ListView(
                  children: [
                    for (int i = 0; i < 20; i++)
                      SizedBox(height: 100, child: Text('item $i')),
                  ],
                ),
              ),
            ),
            const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 160,
              child: ColoredBox(color: Colors.black),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -5000));
    await tester.pumpAndSettle();
    // Last item fully above the 160 bar.
    expect(tester.getBottomLeft(find.text('item 19')).dy, lessThanOrEqualTo(640));
    // Closing: content reclaims full height, no gap.
    playbackBarHeight.value = 0;
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(ListView)).height, 800);
  });
}
