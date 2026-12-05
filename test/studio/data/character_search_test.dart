import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Gallery search by franchise / source kind (round 25, agent G
/// item 8): searching e.g. "beastars" matches a mainstream
/// character's franchise, "anime" its source kind — the same
/// haystack the gallery filter and the characters search share.
void main() {
  final StudioCharacter legoshi = StudioCharacter(
    name: 'Legoshi',
    type: CharacterType.mainstream,
    species: 'Wolf',
    franchise: 'Beastars',
    sourceKind: 'anime',
    tags: const ['legoshi'],
  );
  final StudioCharacter luna = StudioCharacter(
    name: 'Luna',
    species: 'Mare',
    tags: const ['luna'],
  );

  test('franchise matches', () {
    expect(characterMatchesQuery(legoshi, 'beastars'), isTrue);
    expect(characterMatchesQuery(legoshi, 'BEASTARS'), isTrue);
    expect(characterMatchesQuery(luna, 'beastars'), isFalse);
  });

  test('source kind matches', () {
    expect(characterMatchesQuery(legoshi, 'anime'), isTrue);
    expect(characterMatchesQuery(luna, 'anime'), isFalse);
  });

  test('name, species and tags still match', () {
    expect(characterMatchesQuery(legoshi, 'legoshi'), isTrue);
    expect(characterMatchesQuery(legoshi, 'wolf'), isTrue);
    expect(characterMatchesQuery(luna, 'mare'), isTrue);
    expect(characterMatchesQuery(luna, 'luna'), isTrue);
    expect(characterMatchesQuery(legoshi, 'luna'), isFalse);
  });

  test('multi-word queries need every word in the haystack', () {
    expect(characterMatchesQuery(legoshi, 'beastars wolf'), isTrue);
    expect(characterMatchesQuery(legoshi, 'beastars mare'), isFalse);
  });

  test('empty query matches everything', () {
    expect(characterMatchesQuery(legoshi, ''), isTrue);
    expect(characterMatchesQuery(luna, '  '), isTrue);
  });
}
