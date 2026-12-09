import 'package:e1547/post/post.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Hot window bar is a compact themed row', (tester) async {
    int? number;
    String? unit;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(title: const Text('Hot')),
          body: Column(
            children: [
              HotWindowBar(
                number: 30,
                unit: 'years',
                onNumber: (value) => number = value,
                onUnit: (value) => unit = value,
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Hot window'), findsOneWidget);
    expect(find.text('ago'), findsOneWidget);
    // Below the app bar, compact height (regression: the bar
    // used to wrap the page and render huge over the status bar).
    final double barTop = tester.getTopLeft(find.text('Hot window')).dy;
    final double appBarBottom = tester.getBottomLeft(find.byType(AppBar)).dy;
    expect(barTop, greaterThan(appBarBottom));
    expect(tester.getSize(find.byType(HotWindowBar)).height, lessThan(64));

    await tester.enterText(find.byType(TextFormField), '2');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    expect(number, 2);

    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('weeks').last);
    await tester.pumpAndSettle();
    expect(unit, 'weeks');
  });
}
