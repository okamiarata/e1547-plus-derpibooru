import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/widget/drawer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

void main() {
  testWidgets('§961 columns persist per mode and drive shared grids', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final Settings settings = await Settings.getInstance();
    expect(settings.gridColumnsFor(DrawerMode.viewer), 0);
    settings.setGridColumnsFor(DrawerMode.viewer, 3);
    settings.setGridColumnsFor(DrawerMode.streaming, 2);
    expect(settings.gridColumnsFor(DrawerMode.viewer), 3);
    expect(settings.gridColumnsFor(DrawerMode.streaming), 2);
    expect(settings.gridColumnsFor(DrawerMode.manga), 0);

    late SliverGridDelegate delegate;
    late int crossAxisCount;
    await tester.pumpWidget(
      Provider<Settings>.value(
        value: settings,
        child: MaterialApp(
          builder: (context, child) => TileCustomizationScope(child: child!),
          home: TileLayout(
            child: Builder(
              builder: (context) {
                delegate = customGridDelegate(context);
                crossAxisCount = TileLayout.of(context).crossAxisCount;
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      ),
    );
    expect(crossAxisCount, 3);
    expect(
      (delegate as SliverGridDelegateWithFixedCrossAxisCount).crossAxisCount,
      3,
    );

    settings.setGridColumnsFor(DrawerMode.viewer, 0);
    await tester.pump();
    expect(delegate, isA<SliverGridDelegateWithMaxCrossAxisExtent>());
  });

  testWidgets('§961 Posts drawer offers Auto and exact columns', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final Settings settings = await Settings.getInstance();
    await tester.pumpWidget(
      Provider<Settings>.value(
        value: settings,
        child: MaterialApp(
          home: Scaffold(
            body: DrawerDenySwitchBody(
              denying: false,
              blockedCount: 0,
              entryCounts: const {},
              allowedList: const [],
              updateDenying: (_) {},
              updateAllowedList: (_) {},
            ),
          ),
        ),
      ),
    );
    expect(find.text('Grid columns'), findsOneWidget);
    expect(find.text('Auto'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, '4'));
    await tester.pump();
    expect(settings.gridColumnsFor(DrawerMode.viewer), 4);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Auto'));
    await tester.pump();
    expect(settings.gridColumnsFor(DrawerMode.viewer), 0);
  });
}
