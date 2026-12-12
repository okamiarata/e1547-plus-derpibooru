import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§157 every character category has its own icon', () {
    final List<IconData> icons = [
      for (final CharacterType type in CharacterType.values)
        characterTypeIcon(type),
    ];
    expect(icons.toSet(), hasLength(CharacterType.values.length));
    expect(characterTypeIcon(CharacterType.oc), Icons.person);
    expect(characterTypeIcon(CharacterType.fursona), Icons.pets);
    expect(characterTypeIcon(CharacterType.ponysona), horseshoeIcon);
    expect(characterTypeIcon(CharacterType.roleplay), d20Icon);
    expect(characterTypeIcon(CharacterType.mainstream), Icons.movie);
  });

  testWidgets('§157 horseshoe and d20 paint by hand', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Row(
          children: [
            CharacterTypeIcon(CharacterType.ponysona),
            CharacterTypeIcon(CharacterType.roleplay),
          ],
        ),
      ),
    );
    expect(
      find.descendant(of: find.byType(Row), matching: find.byType(CustomPaint)),
      findsNWidgets(2),
    );
    expect(find.byType(Icon), findsNothing);
  });
}
