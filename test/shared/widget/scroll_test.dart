import 'package:e1547/shared/shared.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> show(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 300,
            height: 100,
            child: ScrollEdgeFade(
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: 8,
                itemBuilder: (context, index) =>
                    SizedBox.square(dimension: 100, child: Text('$index')),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets('scrolling gives the mask a new shader', (tester) async {
    await show(tester);
    await tester.pump();
    final before = tester.widget<ShaderMask>(find.byType(ShaderMask));

    // Past kTouchSlop, so that the row scrolls into the ramp.
    await tester.drag(find.text('1'), const Offset(-(kTouchSlop + 12), 0));
    await tester.pump();
    final after = tester.widget<ShaderMask>(find.byType(ShaderMask));

    // Equality, not identity: a tear-off yields a fresh object that still
    // compares equal, which is exactly what stops the mask from repainting.
    expect(after.shaderCallback, isNot(equals(before.shaderCallback)));
  });

  testWidgets('the child stops short of the masked bounds', (tester) async {
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetDevicePixelRatio);

    await show(tester);
    await tester.pump();

    final viewport = tester.getSize(find.byType(ListView)).width;

    expect(viewport, 300 - 2 * (1 / 2.625));
  });

  Future<({ScrollController horizontal, ScrollController vertical})>
  showWheelRow(WidgetTester tester, {VoidCallback? onChipTap}) async {
    final ScrollController horizontal = ScrollController();
    final ScrollController vertical = ScrollController();
    addTearDown(horizontal.dispose);
    addTearDown(vertical.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            controller: vertical,
            children: [
              SizedBox(
                width: 300,
                height: 56,
                child: HorizontalWheelScrollView(
                  controller: horizontal,
                  child: Row(
                    children: [
                      for (int i = 0; i < 8; i++)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text('Wiki $i'),
                            selected: false,
                            onSelected: (_) => onChipTap?.call(),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 1200),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    return (horizontal: horizontal, vertical: vertical);
  }

  testWidgets('vertical mouse wheel scrolls a horizontal chip row', (
    tester,
  ) async {
    int taps = 0;
    final controllers = await showWheelRow(tester, onChipTap: () => taps++);
    await tester.tap(find.text('Wiki 0'));
    expect(taps, 1);

    final TestPointer mouse = TestPointer(1, PointerDeviceKind.mouse);
    mouse.hover(tester.getCenter(find.byType(HorizontalWheelScrollView)));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 120)));
    await tester.pumpAndSettle();

    expect(controllers.horizontal.offset, greaterThan(0));
    expect(controllers.vertical.offset, 0);
  });

  testWidgets('wheel at the row end falls through to vertical scroll', (
    tester,
  ) async {
    final controllers = await showWheelRow(tester);
    controllers.horizontal.jumpTo(
      controllers.horizontal.position.maxScrollExtent,
    );
    await tester.pump();

    final TestPointer mouse = TestPointer(1, PointerDeviceKind.mouse);
    mouse.hover(tester.getCenter(find.byType(HorizontalWheelScrollView)));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 120)));
    await tester.pumpAndSettle();

    expect(
      controllers.horizontal.offset,
      controllers.horizontal.position.maxScrollExtent,
    );
    expect(controllers.vertical.offset, greaterThan(0));
  });

  testWidgets('vertical trackpad scroll is not converted', (tester) async {
    final controllers = await showWheelRow(tester);
    final TestPointer trackpad = TestPointer(1, PointerDeviceKind.trackpad);
    trackpad.hover(tester.getCenter(find.byType(HorizontalWheelScrollView)));
    await tester.sendEventToBinding(trackpad.scroll(const Offset(0, 120)));
    await tester.pumpAndSettle();

    expect(controllers.horizontal.offset, 0);
    expect(controllers.vertical.offset, greaterThan(0));
  });
}
