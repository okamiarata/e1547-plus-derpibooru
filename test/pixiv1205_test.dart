import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // §1205: the selected Pixiv/FANBOX/BOOTH button filled
  // with the gold accent kept the gold foreground, so its
  // label was invisible (Okami PC 2026-12-30).
  test('onAccentColor contrasts the default gold', () {
    expect(onAccentColor(const Color(0xFFFCB328)), Colors.black);
  });

  test('onAccentColor contrasts a dark accent', () {
    expect(onAccentColor(const Color(0xFF7B61FF)), Colors.white);
  });

  testWidgets('selected selector label is not gold on gold', (tester) async {
    const Color gold = Color(0xFFFCB328);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          colorScheme: const ColorScheme.dark(
            primary: gold,
            primaryContainer: gold,
          ),
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => OutlinedButton(
              onPressed: () {},
              style: OutlinedButton.styleFrom(
                backgroundColor: Theme.of(
                  context,
                ).colorScheme.primaryContainer,
                foregroundColor: onAccentColor(
                  Theme.of(context).colorScheme.primaryContainer,
                ),
              ),
              child: const Text('Pixiv'),
            ),
          ),
        ),
      ),
    );
    final Text text = tester.widget<Text>(find.text('Pixiv'));
    expect(text.style?.color, isNot(gold));
    final DefaultTextStyle style = tester.widget<DefaultTextStyle>(
      find
          .ancestor(
            of: find.text('Pixiv'),
            matching: find.byType(DefaultTextStyle),
          )
          .first,
    );
    expect(style.style.color, Colors.black);
  });
}
