import 'dart:async';

import 'package:e1547/app/widget/loading.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// §665: switching source (Derpibooru→e621) must not
/// cover the app with the black splash while traits
/// reload, and a hung activation ends in an error.
void main() {
  testWidgets('§665 reload keeps child visible, no splash', (tester) async {
    final Completer<String> first = Completer<String>()..complete('a');
    final Completer<String> second = Completer<String>();
    Future<String> future = first.future;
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
              );
            },
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('child a'), findsOneWidget);
    setOuter(() { future = second.future; });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // Previous section stays mounted; no splash hexagon.
    expect(find.text('child a'), findsOneWidget);
    second.complete('b');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('child b'), findsOneWidget);
  });

  testWidgets('§665 hung activation times out with error', (tester) async {
    final Completer<String> hung = Completer<String>();
    await tester.pumpWidget(
      MaterialApp(
        home: LoadingShell(
          child: LoadingLayer<String>(
            future: hung.future,
            builder: (context, value) => Text('child $value'),
            errorToString: (error) => 'Failed: $error',
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 26));
    await tester.pump();
    expect(find.textContaining('did not answer'), findsWidgets);
  });
}
