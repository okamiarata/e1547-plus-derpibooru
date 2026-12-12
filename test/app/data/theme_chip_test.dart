import 'package:e1547/app/app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // §154: the selected secondary chip sits on the accent color,
  // so its label must adapt like the primary segmented button:
  // dark text on the light default yellow, light text on a dark
  // accent. Before, secondaryLabelStyle stayed null and the
  // label rendered light on yellow.
  for (final (AppTheme theme, Color expected) in <(AppTheme, Color)>[
    (AppTheme.dark, Colors.black),
    (AppTheme.narinder, Colors.white),
  ]) {
    testWidgets('selected chip label contrasts on ${theme.name}', (
      tester,
    ) async {
      final ThemeData data = theme.data;
      expect(data.chipTheme.selectedColor, data.colorScheme.primary);
      expect(data.chipTheme.secondaryLabelStyle?.color, expected);
      expect(data.chipTheme.checkmarkColor, expected);

      await tester.pumpWidget(
        MaterialApp(
          theme: data,
          home: Scaffold(
            body: ChoiceChip(
              label: const Text('All media'),
              selected: true,
              onSelected: (_) {},
            ),
          ),
        ),
      );
      final RichText rich = tester.widget<RichText>(
        find.descendant(
          of: find.byType(ChoiceChip),
          matching: find.byType(RichText),
        ),
      );
      expect(rich.text.style?.color, expected);
    });
  }
}
