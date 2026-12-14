import 'package:e1547/identity/widget/input.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('§343 Inkbunny/Weasyl keys skip the e621 24/32 check', (
    tester,
  ) async {
    for (final ApikeyFormField field in [
      ApikeyFormField(controller: TextEditingController(), inkbunny: true),
      ApikeyFormField(controller: TextEditingController(), weasyl: true),
    ]) {
      final GlobalKey<FormState> key = GlobalKey<FormState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Form(key: key, child: field),
          ),
        ),
      );
      // A short non-e621-shaped key: the old generic
      // validator rejected this with the 24/32 message.
      await tester.enterText(find.byType(TextFormField), 'abc-123_XY');
      expect(key.currentState!.validate(), isTrue);
      await tester.enterText(find.byType(TextFormField), '');
      expect(key.currentState!.validate(), isFalse);
    }
  });

  testWidgets('§343 unknown source key is not length-blocked', (tester) async {
    final GlobalKey<FormState> key = GlobalKey<FormState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Form(
            key: key,
            child: ApikeyFormField(controller: TextEditingController()),
          ),
        ),
      ),
    );
    await tester.enterText(
      find.byType(TextFormField),
      'a-very-long-key_with-symbols.1234567890',
    );
    expect(key.currentState!.validate(), isTrue);
  });

  testWidgets('§343 e621 keeps its 24/32 check', (tester) async {
    final GlobalKey<FormState> key = GlobalKey<FormState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Form(
            key: key,
            child: ApikeyFormField(
              controller: TextEditingController(),
              e621Like: true,
            ),
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextFormField), 'abc-123_XY');
    expect(key.currentState!.validate(), isFalse);
    await tester.pump();
    expect(find.textContaining('24 or 32'), findsOneWidget);
  });
}
