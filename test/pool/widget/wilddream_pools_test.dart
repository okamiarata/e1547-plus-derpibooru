import 'package:e1547/pool/pool.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('WildDream pools grid shows comic folders', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WildDreamPoolsPage(
            loader: (token) async => const [
              WildDreamComicFolder(
                id: 679,
                username: 'dorm305',
                name: 'Bethellium',
              ),
            ],
            coverLoader: (folder, token) async => null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bethellium'), findsOneWidget);
    expect(find.text('dorm305'), findsOneWidget);
    expect(find.textContaining('has no pools'), findsNothing);
  });
}
