import 'package:e1547/post/post.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// §551: vertical/square videos adapt to the available width
/// in detail and fullscreen, using the player's real size
/// over placeholder post metadata.
void main() {
  test('real player size wins over metadata aspect', () {
    // Vertical video, landscape placeholder metadata.
    expect(
      videoDisplayAspectRatio(fallback: 16 / 9, width: 720, height: 1280),
      closeTo(9 / 16, 0.001),
    );
    // Square video, landscape placeholder metadata.
    expect(
      videoDisplayAspectRatio(fallback: 16 / 9, width: 1080, height: 1080),
      1,
    );
    // Display size / aspect win over raw size.
    expect(
      videoDisplayAspectRatio(
        fallback: 16 / 9,
        width: 720,
        height: 1280,
        displayWidth: 1080,
        displayHeight: 1080,
      ),
      1,
    );
    expect(
      videoDisplayAspectRatio(fallback: 16 / 9, aspect: 9 / 16),
      closeTo(9 / 16, 0.001),
    );
    // Unknown player size keeps the post aspect.
    expect(videoDisplayAspectRatio(fallback: 4 / 3), closeTo(4 / 3, 0.001));
  });

  Future<Size> boxSize(
    WidgetTester tester, {
    required double aspect,
    required Size surface,
  }) async {
    tester.view.physicalSize = surface;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: VideoFitWidthBox(
              aspectRatio: aspect,
              child: const ColoredBox(color: Colors.black),
            ),
          ),
        ),
      ),
    );
    return tester.getSize(find.byType(VideoFitWidthBox));
  }

  testWidgets('vertical video takes the full width in detail', (tester) async {
    // Detail list: bounded width, unbounded-ish height.
    final Size size = await boxSize(
      tester,
      aspect: 9 / 16,
      surface: const Size(400, 800),
    );
    expect(size.width, 400);
    expect(size.height, closeTo(400 * 16 / 9, 0.1));
  });

  testWidgets('square video takes the full width', (tester) async {
    final Size size = await boxSize(
      tester,
      aspect: 1,
      surface: const Size(400, 800),
    );
    expect(size, const Size(400, 400));
  });

  testWidgets('fullscreen vertical fits height without cropping', (
    tester,
  ) async {
    // Very tall video in a short fullscreen: largest fitting
    // size, centered, never wider/taller than the screen.
    final Size size = await boxSize(
      tester,
      aspect: 9 / 21,
      surface: const Size(400, 800),
    );
    expect(size.height, 800);
    expect(size.width, closeTo(800 * 9 / 21, 0.1));
  });
}
