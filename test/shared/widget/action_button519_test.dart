import 'package:e1547/shared/widget/button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<({Color? icon, Color? label})> pump(
    WidgetTester tester, {
    required ThemeData theme,
    Color? color,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: ActionButton(
            color: color,
            icon: const Icon(Icons.share),
            label: const Text('share'),
            onTap: () {},
          ),
        ),
      ),
    );
    final IconTheme iconTheme = tester.widget<IconTheme>(
      find
          .ancestor(
            of: find.byIcon(Icons.share),
            matching: find.byType(IconTheme),
          )
          .first,
    );
    final DefaultTextStyle labelStyle = tester.widget<DefaultTextStyle>(
      find
          .ancestor(
            of: find.text('share'),
            matching: find.byType(DefaultTextStyle),
          )
          .first,
    );
    return (icon: iconTheme.data.color, label: labelStyle.style.color);
  }

  testWidgets('§519 dark sheet buttons are white, icon and label', (
    tester,
  ) async {
    final ThemeData dark = ThemeData(
      brightness: Brightness.dark,
      colorScheme: const ColorScheme.dark(onSurface: Colors.white),
    );
    final result = await pump(tester, theme: dark);
    expect(result.icon, Colors.white);
    expect(result.label, Colors.white);
  });

  testWidgets('§519 light palette stays readable, not white-on-white', (
    tester,
  ) async {
    final ThemeData light = ThemeData(
      brightness: Brightness.light,
      colorScheme: const ColorScheme.light(onSurface: Colors.black87),
    );
    final result = await pump(tester, theme: light);
    expect(result.icon, Colors.black87);
    expect(result.label, Colors.black87);
  });

  testWidgets('§519 explicit accent colour still wins (subscribed)', (
    tester,
  ) async {
    final ThemeData dark = ThemeData(
      brightness: Brightness.dark,
      colorScheme: const ColorScheme.dark(onSurface: Colors.white),
    );
    final result = await pump(tester, theme: dark, color: Colors.amber);
    expect(result.icon, Colors.amber);
    expect(result.label, Colors.amber);
  });
}
