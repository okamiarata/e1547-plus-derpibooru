import 'package:e1547/post/post.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('§443 Reading keeps natural width and row scrolls at 360px', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChangeNotifierProvider(
            create: (_) => GalleryContentTypeController(),
            child: const GalleryContentTypeBar(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final Finder readingText = find.text('Reading');
    expect(readingText, findsOneWidget);
    final Finder readingChip = find.ancestor(
      of: readingText,
      matching: find.byType(ChoiceChip),
    );
    final Size chipSize = tester.getSize(readingChip);
    final Size textSize = tester.getSize(readingText);
    // Icon + label + horizontal padding must fit inside the
    // border: the old fixed 76px mobile width clipped it.
    expect(chipSize.width, greaterThan(textSize.width + 40));

    // The natural-width row is wider than 360px, so it
    // scrolls: dragging reveals the last button.
    await tester.drag(find.byType(Scrollable).first, const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(find.text('Web'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
