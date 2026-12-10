import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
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

    await tester.enterText(find.byType(TextField), '2');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    expect(number, 2);

    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('weeks').last);
    await tester.pumpAndSettle();
    expect(unit, 'weeks');
  });

  testWidgets('Hot window applies itself and syncs Tags', (tester) async {
    int? number;
    String? unit;
    final PostParamsController params = PostParamsController(
      initial: const PostParams(tags: 'pony order:rank hotwindow:30years'),
    );
    addTearDown(params.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChangeNotifierProvider<PostParamsController>.value(
            value: params,
            child: HotWindowBar(
              number: 30,
              unit: 'years',
              onNumber: (value) => number = value,
              onUnit: (value) => unit = value,
            ),
          ),
        ),
      ),
    );

    // Typing alone applies after the debounce, exactly like
    // writing order:rank hotwindow:5years by hand, and the
    // other tags survive.
    await tester.enterText(find.byType(TextField), '5');
    await tester.pump(const Duration(milliseconds: 700));
    expect(number, 5);
    expect(params.value.tags, 'pony order:rank hotwindow:5years');

    // The check applies an uncommitted edit immediately.
    await tester.enterText(find.byType(TextField), '3');
    await tester.tap(find.byTooltip('Apply hot window'));
    await tester.pump();
    expect(number, 3);
    expect(params.value.tags, 'pony order:rank hotwindow:3years');

    // Changing the unit commits the pending number with it
    // instead of discarding the edit.
    await tester.enterText(find.byType(TextField), '2');
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('weeks').last);
    await tester.pumpAndSettle();
    expect(number, 2);
    expect(unit, 'weeks');
    expect(params.value.tags, 'pony order:rank hotwindow:2weeks');

    // Writing the window manually in Tags syncs back into
    // the control and persistence.
    params.update(
      (value) => value.copyWith(tags: 'pony order:rank hotwindow:7months'),
    );
    await tester.pump();
    expect(number, 7);
    expect(unit, 'months');
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      '7',
    );
  });
}
