import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('§517 character tile is the exact post design: ⋮ in the '
      'strip, painted type glyph, never + or tofu', (tester) async {
    final AppDatabase db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 200,
            height: 240,
            child: CharacterPostTile(
              character: StudioCharacter(
                id: 3,
                name: 'Tersffer Lyx',
                type: CharacterType.roleplay,
              ),
              repository: CharacterRepository(database: db),
              onTap: () {},
            ),
          ),
        ),
      ),
    );
    expect(find.byType(ElementTile), findsOneWidget);
    expect(find.text('Tersffer Lyx'), findsOneWidget);
    // White ⋮ in the strip, like every post tile.
    final Icon menu = tester.widget<Icon>(find.byIcon(Icons.more_vert));
    expect(menu.color, Colors.white);
    expect(find.byIcon(Icons.add), findsNothing);
    // d20 glyph is painted, not rendered as a font Icon
    // (the sentinel showed a tofu box in Fiction Home).
    expect(find.byType(CharacterTypeIcon), findsOneWidget);
    expect(find.byIcon(d20Icon), findsNothing);
    // Menu carries Share/Export + folder organize.
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);
    expect(find.text('Move to…'), findsOneWidget);
    expect(find.text('Remove from folder'), findsOneWidget);
  });
}
