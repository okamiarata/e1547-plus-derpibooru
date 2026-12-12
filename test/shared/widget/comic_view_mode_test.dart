import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Okami, 2026-12-12: a very long sideways page lost its
  // top and showed a grey box below.
  testWidgets('long lateral page starts at top, scrolls, resets per page', (
    tester,
  ) async {
    Widget page(int id) => MaterialApp(
      home: Scaffold(
        body: SizedBox(
          height: 400,
          child: LateralComicPage(
            pageKey: id,
            child: Column(
              children: [
                Text('top-$id'),
                const SizedBox(height: 1200),
                Text('bottom-$id'),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.pumpWidget(page(1));
    expect(find.text('top-1'), findsOneWidget);
    expect(tester.getTopLeft(find.text('top-1')).dy, lessThan(50));

    await tester.drag(find.text('top-1'), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('top-1')).dy, lessThan(-100));

    // The next page never inherits the previous offset.
    await tester.pumpWidget(page(2));
    expect(find.text('top-2'), findsOneWidget);
    expect(tester.getTopLeft(find.text('top-2')).dy, lessThan(50));
  });
}
