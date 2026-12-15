import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('§391 collapsed content keeps normal layout, scaled', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Size? logical;
    await tester.pumpWidget(
      MaterialApp(
        // Test font is far wider than device Roboto; scale
        // text so the four Requests chips fit as on phone.
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(0.35)),
          child: child!,
        ),
        home: Row(
          children: [
            const SizedBox(width: 48),
            Expanded(
              child: CollapsedContentScale(
                screenSize: const Size(390, 800),
                railWidth: 48,
                menuWidth: 48,
                expansion: 0,
                child: Builder(
                  builder: (context) {
                    logical = MediaQuery.sizeOf(context);
                    return Scaffold(
                      body: ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          SegmentedButton<String>(
                            segments: const [
                              ButtonSegment(value: 'all', label: Text('All')),
                              ButtonSegment(
                                value: 'local',
                                label: Text('Local'),
                              ),
                              ButtonSegment(
                                value: 'imported',
                                label: Text('Imported'),
                              ),
                            ],
                            selected: const {'all'},
                            onSelectionChanged: (_) {},
                          ),
                          // Requests media chips: in normal
                          // form all four fit; collapsed must
                          // look the same, Mixed Media edge
                          // included, not cut by the rail.
                          const HorizontalWheelScrollView(
                            child: Row(
                              children: [
                                ChoiceChip(
                                  label: Text('All media'),
                                  selected: true,
                                ),
                                SizedBox(width: 8),
                                ChoiceChip(
                                  label: Text('Digital'),
                                  selected: false,
                                ),
                                SizedBox(width: 8),
                                ChoiceChip(
                                  label: Text('Tradicional'),
                                  selected: false,
                                ),
                                SizedBox(width: 8),
                                ChoiceChip(
                                  label: Text('Mixed Media'),
                                  selected: false,
                                ),
                              ],
                            ),
                          ),
                          const Card(child: ListTile(title: Text('Story'))),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    // Normal logical width is preserved beside the rail.
    expect(logical!.width, closeTo(390, 0.01));
    expect(logical!.height, greaterThan(800));
    // Segmented/chips/card render complete, no overflow.
    expect(find.text('Imported'), findsOneWidget);
    expect(find.text('Mixed Media'), findsOneWidget);
    final Rect mixed = tester.getRect(
      find.widgetWithText(ChoiceChip, 'Mixed Media'),
    );
    expect(mixed.right, lessThanOrEqualTo(390));
    expect(mixed.left, greaterThanOrEqualTo(48));
    expect(find.text('Story'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Painted content fits the remaining width.
    final Rect card = tester.getRect(find.byType(Card));
    expect(card.right, lessThanOrEqualTo(390));
    expect(card.left, greaterThanOrEqualTo(48));
  });

  test('§391 scale eases to normal density as menu unrolls', () {
    const CollapsedContentScale rail = CollapsedContentScale(
      screenSize: Size(390, 800),
      railWidth: 48,
      menuWidth: 48,
      expansion: 0,
      child: SizedBox(),
    );
    const CollapsedContentScale open = CollapsedContentScale(
      screenSize: Size(390, 800),
      railWidth: 48,
      menuWidth: 304,
      expansion: 1,
      child: SizedBox(),
    );
    expect(rail.scale, closeTo(342 / 390, 0.001));
    expect(open.scale, 1);
  });
}
