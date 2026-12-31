import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1250 (Okami 2026-12-30 16:56 CST PC Picarto live:
/// «El streaming se esta reproduciendo detras de la
/// descripción y el boton de pantalla completa»): the
/// direct-live detail column gave the stage unbounded
/// height, so stage + live bar overflowed the detail's
/// capped media box and painted behind the description
/// and the fullscreen actions row. The stage now fits
/// the height left after reserving the bar (§852 shape).
void main() {
  test('§1250 wide PC detail: stage + bar fit the capped box', () {
    // Capture geometry: ~912 wide main column, media
    // box capped at 0.8 * 720 = 576.
    final Size? box = directLiveDetailStageSize(
      const Size(912, 576),
      aspectRatio: 16 / 9,
    );
    expect(box, isNotNull);
    expect(box!.height + 52, lessThanOrEqualTo(576));
    expect(box.width, lessThanOrEqualTo(912));
    expect(box.width / box.height, closeTo(16 / 9, 0.001));
  });

  test('§1250 short window: stage shrinks, never overflows', () {
    final Size? box = directLiveDetailStageSize(
      const Size(912, 400),
      aspectRatio: 16 / 9,
    );
    expect(box, isNotNull);
    expect(box!.height, 400 - 52);
    expect(box.width, closeTo((400 - 52) * 16 / 9, 0.1));
    expect(box.height + 52, 400);
  });

  test('§1250 unbounded height keeps the plain fit-width stage', () {
    expect(
      directLiveDetailStageSize(
        const Size(400, double.infinity),
        aspectRatio: 16 / 9,
      ),
      isNull,
    );
    // No room for stage + bar: no containment box.
    expect(
      directLiveDetailStageSize(const Size(912, 52), aspectRatio: 16 / 9),
      isNull,
    );
  });

  testWidgets('§1250 contained column does not overflow its box', (
    tester,
  ) async {
    // Reproduce the detail shape: capped box, stage +
    // 52 bar column, description right below. Before
    // §1250 the stage took width/aspect unbounded and
    // the column overflowed behind the description.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 400),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final Size? box = directLiveDetailStageSize(
                      constraints.biggest,
                      aspectRatio: 16 / 9,
                    );
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Center(
                          child: SizedBox(
                            width: box!.width,
                            height: box.height,
                            child: const ColoredBox(color: Colors.black),
                          ),
                        ),
                        const SizedBox(height: 52),
                      ],
                    );
                  },
                ),
              ),
              const Text('description'),
            ],
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final Rect description = tester.getRect(find.text('description'));
    expect(description.top, lessThanOrEqualTo(400));
  });

  test('§1250 live branch contains and clips the stage', () {
    final String post = File(
      'lib/post/widget/shared/video.dart',
    ).readAsStringSync();
    expect(post, contains('directLiveDetailStageSize('));
    expect(post, contains('ClipRect(child: stage)'));
    // Non-live detail and fullscreen keep the plain
    // stage; the live bar row itself is unchanged.
    expect(post, contains('if (!showLiveBar || !player.isLive) return stage;'));
    expect(post, contains('showFullscreen: false'));
  });
}
