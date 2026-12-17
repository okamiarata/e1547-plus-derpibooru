import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('source menu sheet has close and selected row', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SourceMenuSheet(
            title: 'Sources',
            children: [
              SourceMenuSection('Active'),
              SourceMenuTile(
                leading: Icon(Icons.source),
                title: 'Pixiv · Anonymous',
                subtitle: 'pixiv.net',
                selected: true,
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('Sources'), findsOneWidget);
    expect(find.byIcon(Icons.close), findsOneWidget);
    expect(find.byIcon(Icons.check), findsOneWidget);
    // §619: the shared chosen-source check, same widget
    // Manage accounts and every selector show.
    expect(find.byKey(const Key('selected-source-check')), findsOneWidget);
    expect(find.byType(SelectedSourceCheck), findsOneWidget);
    expect(find.text('Pixiv · Anonymous'), findsOneWidget);
  });

  test('AI source/tag helpers', () {
    expect(isAiSourceHost('https://blep.art'), isTrue);
    expect(isAiSourceHost('https://tantabus.ai'), isTrue);
    expect(isAiSourceHost('https://e621.net'), isFalse);
    expect(hasAiTag(['ai_generated']), isTrue);
    expect(hasAiTag(['wolf']), isFalse);
  });

  testWidgets('source empty state', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SourceEmptyState(
            icon: Icons.source,
            title: 'No source selected',
            message: 'Add one',
            buttonLabel: 'Add account / source',
            onPressed: () {},
          ),
        ),
      ),
    );
    expect(find.text('No source selected'), findsOneWidget);
    expect(find.text('Add account / source'), findsOneWidget);
  });
}
