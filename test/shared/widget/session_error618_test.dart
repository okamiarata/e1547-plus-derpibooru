import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('§618 session alert grey with direct Sign in', (tester) async {
    bool signedIn = false;
    final ThemeData theme = ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.red),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: SessionErrorCard(
            title: 'Could not load DeviantArt',
            message: 'Session expired — sign in again.',
            onRetry: () {},
            onSignIn: () => signedIn = true,
          ),
        ),
      ),
    );
    final Card card = tester.widget(find.byType(Card));
    expect(card.color, theme.colorScheme.surfaceContainerHighest);
    expect(find.byIcon(Icons.warning_amber_outlined), findsOneWidget);
    await tester.tap(find.text('Sign in'));
    expect(signedIn, isTrue);
  });
}
