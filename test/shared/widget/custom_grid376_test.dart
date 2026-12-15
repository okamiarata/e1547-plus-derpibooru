import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

void main() {
  testWidgets('§376 tile size and quilt drive shared grid delegate', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final Settings settings = await Settings.getInstance();
    late SliverGridDelegate delegate;
    await tester.pumpWidget(
      Provider<Settings>.value(
        value: settings,
        child: MaterialApp(
          builder: (context, child) => TileCustomizationScope(child: child!),
          home: Builder(
            builder: (context) {
              delegate = customGridDelegate(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    SliverGridDelegateWithMaxCrossAxisExtent extent() =>
        delegate as SliverGridDelegateWithMaxCrossAxisExtent;
    // Defaults match the old hardcoded 220 / square quilt.
    expect(extent().maxCrossAxisExtent, closeTo(220, 0.001));
    expect(extent().childAspectRatio, closeTo(1 / 1.2, 0.001));
    settings.tileSize.value = 100;
    settings.quilt.value = GridQuilt.vertical;
    await tester.pump();
    expect(extent().maxCrossAxisExtent, closeTo(110, 0.001));
    expect(extent().childAspectRatio, 0.72);
  });

  testWidgets('§376 delegate falls back without Settings ancestor', (
    tester,
  ) async {
    late SliverGridDelegate delegate;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            delegate = customGridDelegate(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(
      (delegate as SliverGridDelegateWithMaxCrossAxisExtent).maxCrossAxisExtent,
      closeTo(220, 0.001),
    );
  });
}
