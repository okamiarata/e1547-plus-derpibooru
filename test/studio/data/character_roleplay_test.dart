import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// The Roleplay Character type and its roleplay-system field:
/// the type saves and loads, the system saves and loads, and
/// the field is empty for characters that have none.
void main() {
  group('CharacterType.roleplay', () {
    test('fromName parses roleplay and falls back to oc', () {
      expect(CharacterType.fromName('roleplay'), CharacterType.roleplay);
      expect(CharacterType.fromName('nonsense'), CharacterType.oc);
      expect(CharacterType.fromName(null), CharacterType.oc);
      expect(CharacterType.roleplay.label, 'Roleplay Character');
    });

    test('roleplay system round-trips through the database row', () {
      final StudioCharacter character = StudioCharacter(
        name: 'Rin',
        type: CharacterType.roleplay,
        roleplaySystem: 'D&D 5e',
      );
      final StudioCharacter restored = StudioCharacter.fromRow(
        character.toJson(),
      );
      expect(restored.type, CharacterType.roleplay);
      expect(restored.roleplaySystem, 'D&D 5e');
      expect(restored.toJson()['roleplay_system'], 'D&D 5e');
    });

    test('a character without a system reads as empty', () {
      final StudioCharacter restored = StudioCharacter.fromRow({
        'name': 'Mina',
      });
      expect(restored.roleplaySystem, '');
      expect(restored.type, CharacterType.oc);
    });

    test('the system suggestions are the common ones', () {
      expect(kRoleplaySystems, contains('D&D 5e'));
      expect(kRoleplaySystems, contains('Pathfinder 2e'));
      expect(kRoleplaySystems, contains('Call of Cthulhu'));
      expect(kRoleplaySystems, contains('Vampire: The Masquerade'));
      expect(kRoleplaySystems, contains('Freeform'));
    });
  });

  group('CharacterRepository roleplay system', () {
    late AppDatabase sqlite;
    late CharacterRepository repository;

    setUp(() {
      sqlite = AppDatabase(NativeDatabase.memory());
      repository = CharacterRepository(database: sqlite);
    });

    tearDown(() => sqlite.close());

    test('roleplay system saves and loads', () async {
      final int id = await repository.insert(
        StudioCharacter(
          name: 'Rin',
          type: CharacterType.roleplay,
          roleplaySystem: 'Pathfinder 2e',
        ),
      );
      final StudioCharacter? loaded = await repository.get(id);
      expect(loaded?.type, CharacterType.roleplay);
      expect(loaded?.roleplaySystem, 'Pathfinder 2e');

      await repository.update(
        loaded!.copyWith(roleplaySystem: 'Call of Cthulhu'),
      );
      expect((await repository.get(id))?.roleplaySystem, 'Call of Cthulhu');
    });

    test('an existing character without a system reads as empty', () async {
      final int id = await repository.insert(StudioCharacter(name: 'Mina'));
      expect((await repository.get(id))?.roleplaySystem, '');
    });
  });
}
