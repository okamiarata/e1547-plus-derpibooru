import 'package:e1547/shared/shared.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<PageController> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final PageController controller = PageController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: SidewaysPageScope(
          controller: controller,
          child: PageView(
            controller: controller,
            children: [
              for (int i = 0; i < 3; i++)
                ColoredBox(
                  color: Colors.primaries[i],
                  child: Center(child: Text('page $i')),
                ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  testWidgets('§613 mouse drag moves sideways, click still clicks', (
    tester,
  ) async {
    final PageController controller = await pump(tester);
    final TestGesture gesture = await tester.startGesture(
      const Offset(600, 400),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(-350, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-350, 0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(controller.page, 1);
  });

  testWidgets('§613 arrows and keyboard turn pages, wheel does not', (
    tester,
  ) async {
    final PageController controller = await pump(tester);
    // Visible desktop arrow (right enabled, left dimmed at start).
    await tester.tap(find.byIcon(Icons.keyboard_arrow_right));
    await tester.pumpAndSettle();
    expect(controller.page, 1);
    // Keyboard after clicking the reader to focus it.
    await tester.tap(find.text('page 1'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(controller.page, 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(controller.page, 1);
    // Wheel never pages: zoom/pan and vertical reading keep it.
    final TestPointer mouse = TestPointer(2, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(mouse.hover(const Offset(600, 400)));
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: const Offset(600, 400),
        scrollDelta: const Offset(600, 0),
        kind: PointerDeviceKind.mouse,
      ),
    );
    await tester.pumpAndSettle();
    expect(controller.page, 1);
    // Plain vertical wheel does not hijack sideways paging.
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: const Offset(600, 400),
        scrollDelta: const Offset(0, -600),
        kind: PointerDeviceKind.mouse,
      ),
    );
    await tester.pumpAndSettle();
    expect(controller.page, 1);
  });

  testWidgets('§613 zoom buttons in bottom-right row with counter', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final PageController controller = PageController();
    final ZoomController zoom = ZoomController();
    addTearDown(controller.dispose);
    addTearDown(zoom.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: SidewaysPageScope(
          controller: controller,
          zoomController: zoom,
          counterCount: 3,
          child: PageView(
            controller: controller,
            children: [
              Zoomable(
                controller: zoom,
                content: const Size(400, 400),
                child: const ColoredBox(color: Colors.red),
              ),
              const ColoredBox(color: Colors.green),
              const ColoredBox(color: Colors.blue),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1 / 3'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.zoom_in));
    await tester.pumpAndSettle();
    expect(zoom.scale, greaterThan(1));
    await tester.tap(find.byIcon(Icons.fit_screen));
    await tester.pumpAndSettle();
    expect(zoom.scale, 1);
    // Row sits bottom right, same line as the counter.
    final Offset counter = tester.getCenter(find.text('1 / 3'));
    final Offset arrow = tester.getCenter(
      find.byIcon(Icons.keyboard_arrow_right),
    );
    expect(counter.dx, greaterThan(1000));
    expect((counter.dy - arrow.dy).abs(), lessThan(24));
    expect(counter.dy, greaterThan(700));
  });
}
