import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('§447 Subscriptions label fits a narrow tile', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 80,
            child: HomeCountCard(
              icon: Icons.subscriptions_outlined,
              label: 'Subscriptions',
              count: 3,
              onTap: () {},
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final Size card = tester.getSize(find.byType(HomeCountCard));
    final Size text = tester.getRect(find.text('Subscriptions')).size;
    expect(text.width, lessThanOrEqualTo(card.width));
  });
}
