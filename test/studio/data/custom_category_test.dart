import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('custom category values round-trip label and icon choices', () {
    const CustomCategoryDefinition picked = CustomCategoryDefinition(
      label: 'Furry news',
      iconName: 'newspaper',
    );
    const CustomCategoryDefinition imported = CustomCategoryDefinition(
      label: 'Badges',
      iconName: 'star',
      iconFile: 'badge.png',
    );

    expect(parseCustomCategoryName(picked.encodedName), picked);
    expect(FeedCategory.fromName(picked.encodedName).label, 'Furry news');
    expect(FeedCategory.fromName(picked.encodedName).custom, picked);
    expect(PublishedWorkKind.fromName(imported.encodedName)?.label, 'Badges');
    expect(
      PublishedWorkKind.fromName(imported.encodedName)?.custom?.iconFile,
      'badge.png',
    );
    expect(FeedCategory.fromName('mystery'), FeedCategory.general);
    expect(PublishedWorkKind.fromName('mystery'), isNull);
    expect(
      decodeCustomCategories([picked.encodedName, picked.encodedName]),
      [picked],
    );
  });

  testWidgets('feed dropdown creates a category with a picked icon', (
    tester,
  ) async {
    FeedCategory selected = FeedCategory.general;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => FeedCategoryDropdown(
              value: selected,
              onChanged: (value) => setState(() => selected = value),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(FeedCategoryDropdown));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create new category…').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Art news');
    await tester.tap(find.byIcon(Icons.star).last);
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    expect(selected.label, 'Art news');
    expect(selected.custom?.iconName, 'star');
    expect(find.text('Art news'), findsOneWidget);
  });

  testWidgets('creator dropdown creates a category with a picked icon', (
    tester,
  ) async {
    PublishedWorkKind selected = PublishedWorkKind.artwork;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => CreatorCategoryDropdown(
              value: selected,
              onChanged: (value) => setState(() => selected = value),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(CreatorCategoryDropdown));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create new category…').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Badges');
    await tester.tap(find.byIcon(Icons.pets).last);
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    expect(selected.label, 'Badges');
    expect(selected.custom?.iconName, 'pets');
    expect(find.text('Badges'), findsOneWidget);
  });
}
