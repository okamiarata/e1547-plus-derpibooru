import 'package:e1547/post/post.dart';
import 'package:e1547/studio/widget/category_segmented.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('§449 top buttons center icon + label with symmetric padding', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final GalleryContentTypeController controller =
        GalleryContentTypeController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChangeNotifierProvider.value(
            value: controller,
            child: const GalleryContentTypeBar(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Every visible file-type button: the gap from the
    // border to the icon equals the gap from the label
    // to the border (content group centered, §449).
    for (final String label in ['All', 'Image', 'Video', 'Music']) {
      final Finder text = find.text(label);
      final Finder chip = find.ancestor(
        of: text,
        matching: find.byType(ChoiceChip),
      );
      final Rect chipRect = tester.getRect(chip);
      final Rect textRect = tester.getRect(text);
      final Finder icon = find.descendant(
        of: chip,
        matching: find.byType(Icon),
      );
      final Rect iconRect = tester.getRect(icon.first);
      final double leftInset = iconRect.left - chipRect.left;
      final double rightInset = chipRect.right - textRect.right;
      expect(
        (leftInset - rightInset).abs(),
        lessThanOrEqualTo(1),
        reason: '$label insets $leftInset vs $rightInset',
      );
      // No checkmark shifting the selected button.
      expect(
        find.descendant(of: chip, matching: find.byIcon(Icons.check)),
        findsNothing,
      );
    }

    // Reading still fits whole (§443) after scrolling.
    await tester.drag(find.byType(Scrollable).first, const Offset(-300, 0));
    await tester.pumpAndSettle();
    final Rect readingChip = tester.getRect(
      find.ancestor(
        of: find.text('Reading'),
        matching: find.byType(ChoiceChip),
      ),
    );
    final Rect readingText = tester.getRect(find.text('Reading'));
    expect(readingText.right, lessThan(readingChip.right));

    // Selection callback stays wired (tapping needs the
    // Client provider the real page supplies).
    await tester.drag(find.byType(Scrollable).first, const Offset(300, 0));
    await tester.pumpAndSettle();
    final ChoiceChip video = tester.widget(
      find.ancestor(of: find.text('Video'), matching: find.byType(ChoiceChip)),
    );
    expect(video.onSelected, isNotNull);
    expect(controller.value, GalleryContentType.all);
  });

  testWidgets('§449 category segmented shows no shifting checkmark', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CategorySegmentedButton<int>(
            segments: const [
              (value: 0, label: 'Tags', icon: Icons.sell),
              (value: 1, label: 'Pools', icon: Icons.collections),
              (value: 2, label: 'Artists', icon: Icons.person),
            ],
            selected: 0,
            onChanged: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.check), findsNothing);
    expect(find.text('Tags'), findsOneWidget);
  });
}
