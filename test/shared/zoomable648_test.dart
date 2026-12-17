import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _harness(ZoomController controller, Size content) {
  return MaterialApp(
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: 400,
          height: 800,
          child: Zoomable(
            controller: controller,
            content: content,
            child: Center(
              child: AspectRatio(
                aspectRatio: content.aspectRatio,
                child: const ColoredBox(color: Colors.red),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Offset _shift(ZoomController c) =>
    MatrixUtils.transformPoint(c.transformation.value, Offset.zero);

void main() {
  testWidgets('§648 very tall image: width-fit top, vertical pan clamped',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ZoomController controller = ZoomController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_harness(controller, const Size(400, 4000)));
    await tester.pump();
    await tester.pump();
    // Contained width 80 -> cover scale 5, top anchored.
    expect(controller.transformation.value.getMaxScaleOnAxis(), 5);
    expect(_shift(controller).dy, 0);
    final double centredX = _shift(controller).dx;

    // Vertical pan travels down the image.
    await tester.drag(find.byType(Zoomable), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(_shift(controller).dy, lessThan(-200));

    // Cannot leave past the top.
    await tester.drag(find.byType(Zoomable), const Offset(0, 4000));
    await tester.pumpAndSettle();
    expect(_shift(controller).dy, 0);

    // Cannot leave past the bottom: 800 - 800*5 = -3200.
    await tester.drag(find.byType(Zoomable), const Offset(0, -9000));
    await tester.pumpAndSettle();
    expect(_shift(controller).dy, -3200);

    // Horizontal swipe is not consumed as pan at width-fit
    // (it belongs to next/previous post).
    await tester.drag(find.byType(Zoomable), const Offset(-200, 0));
    await tester.pumpAndSettle();
    expect(_shift(controller).dx, centredX);
  });

  testWidgets('§648 wide image horizontal pan still works', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ZoomController controller = ZoomController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_harness(controller, const Size(4000, 400)));
    await tester.pump();
    // Zoomed wide image, panned to the middle.
    controller.transformation.value = Matrix4.identity()
      ..translateByDouble(-400, -800, 0, 1)
      ..scaleByDouble(3, 3, 1, 1);
    await tester.pump();
    final double before = _shift(controller).dx;
    await tester.drag(find.byType(Zoomable), const Offset(-120, 0));
    await tester.pumpAndSettle();
    expect(_shift(controller).dx, lessThan(before - 50));
  });

  testWidgets('§648 pinch zooms a tall image', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ZoomController controller = ZoomController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_harness(controller, const Size(400, 4000)));
    await tester.pump();
    await tester.pump();
    final double before =
        controller.transformation.value.getMaxScaleOnAxis();
    final TestGesture a =
        await tester.startGesture(const Offset(180, 400));
    final TestGesture b =
        await tester.startGesture(const Offset(220, 400));
    await a.moveBy(const Offset(-60, 0));
    await b.moveBy(const Offset(60, 0));
    await tester.pump();
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(
      controller.transformation.value.getMaxScaleOnAxis(),
      greaterThan(before),
    );
  });
}
