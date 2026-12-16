import 'package:e1547/studio/widget/section_folders.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('§572 Home folder tile menu opens section options', (
    tester,
  ) async {
    const SectionFolder folder = SectionFolder(
      id: 'f1',
      section: 'requests',
      title: 'owo',
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SectionFolderMenuButton(
            folder: folder,
            index: 0,
            count: 1,
            allFolders: [folder],
          ),
        ),
      ),
    );
    final Icon icon = tester.widget<Icon>(find.byIcon(Icons.more_vert));
    expect(icon.color, Colors.white);
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text('Edit folder'), findsOneWidget);
    expect(find.text('Move to…'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
  });
}
