import 'package:e1547/studio/widget/category_segmented.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('§573 category labels not cut or wrapped', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CategorySegmentedButton<String>(
            segments: const [
              (value: 'all', label: 'All', icon: Icons.select_all),
              (value: 'pending', label: 'Pending', icon: Icons.schedule),
              (
                value: 'progress',
                label: 'In progress',
                icon: Icons.handyman_outlined,
              ),
              (value: 'done', label: 'Done', icon: Icons.check_circle),
              (
                value: 'delivered',
                label: 'Delivered',
                icon: Icons.local_shipping_outlined,
              ),
            ],
            selected: 'all',
            onChanged: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final String label in [
      'All',
      'Pending',
      'In progress',
      'Done',
      'Delivered',
    ]) {
      final Text text = tester.widget<Text>(find.text(label));
      expect(text.maxLines, 1, reason: label);
      expect(text.softWrap, isFalse, reason: label);
      // One line tall: never wrapped into two lines.
      expect(tester.getSize(find.text(label)).height, lessThan(24));
    }
    // In progress segment wider than the old fixed 96.
    final Size progress = tester.getSize(
      find.ancestor(
        of: find.text('In progress'),
        matching: find.byType(InkWell),
      ),
    );
    expect(progress.width, greaterThan(120));
    expect(tester.takeException(), isNull);
  });
}
