import 'dart:async';

import 'package:e1547/app/widget/loading.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// §671: switching sources sometimes left the black
/// splash (paw + hexagon) forever.
void main() {
  testWidgets('§671 disposing one layer raises no splash', (tester) async {
    bool showSecond = true;
    late StateSetter setOuter;
    await tester.pumpWidget(
      MaterialApp(
        home: LoadingShell(
          child: StatefulBuilder(
            builder: (context, setState) {
              setOuter = setState;
              return Column(
                children: [
                  LoadingLayer<String>(
                    future: Future<String>.value('a'),
                    builder: (context, value) => Text('main $value'),
                  ),
                  if (showSecond)
                    LoadingLayer<String>(
                      future: Future<String>.value('b'),
                      builder: (context, value) => Text('second $value'),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('main a'), findsOneWidget);
    setOuter(() { showSecond = false; });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('main a'), findsOneWidget);
    expect(find.byType(HexagonalLoadingIndicator), findsNothing);
  });

  testWidgets('§671 reload error banner over kept section', (tester) async {
    final Completer<String> second = Completer<String>();
    Future<String> future = Future<String>.value('a');
    late StateSetter setOuter;
    await tester.pumpWidget(
      MaterialApp(
        home: LoadingShell(
          child: StatefulBuilder(
            builder: (context, setState) {
              setOuter = setState;
              return LoadingLayer<String>(
                future: future,
                builder: (context, value) => Text('child $value'),
                errorToString: (error) => 'Switch failed: $error',
              );
            },
          ),
        ),
      ),
    );
    await tester.pump();
    setOuter(() { future = second.future; });
    await tester.pump();
    second.completeError(StateError('nope'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('child a'), findsOneWidget);
    expect(find.textContaining('Switch failed'), findsOneWidget);
    expect(find.byType(HexagonalLoadingIndicator), findsNothing);
  });
}
