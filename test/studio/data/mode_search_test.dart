import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('characterMatchesQuery', () {
    final StudioCharacter character = StudioCharacter(
      name: 'Okami Arata',
      type: CharacterType.fursona,
      species: 'Wolf',
      tags: const ['twilight_sparkle', 'portrait'],
    );

    test('matches name, species and tags, case-insensitively', () {
      expect(characterMatchesQuery(character, 'okami'), isTrue);
      expect(characterMatchesQuery(character, 'WOLF'), isTrue);
      expect(characterMatchesQuery(character, 'twilight'), isTrue);
    });

    test('every word must match somewhere', () {
      expect(characterMatchesQuery(character, 'okami wolf'), isTrue);
      expect(characterMatchesQuery(character, 'okami dragon'), isFalse);
    });

    test('empty query matches everything', () {
      expect(characterMatchesQuery(character, ''), isTrue);
      expect(characterMatchesQuery(character, '   '), isTrue);
    });

    test('type is not searched, only name, species and tags', () {
      expect(characterMatchesQuery(character, 'fursona'), isFalse);
    });
  });

  group('studioMatchesQuery', () {
    test('matches when every word appears in any field', () {
      expect(
        studioMatchesQuery('twilight portrait', [
          'Twilight portrait',
          'Luna',
          'Digital illustration',
          'twilight_sparkle',
        ]),
        isTrue,
      );
      expect(
        studioMatchesQuery('twilight dragon', [
          'Twilight portrait',
          'Luna',
          'Digital illustration',
          'twilight_sparkle',
        ]),
        isFalse,
      );
    });

    test('is case-insensitive and ignores surrounding whitespace', () {
      expect(studioMatchesQuery('  TWILIGHT  ', ['Twilight portrait']), isTrue);
    });

    test('empty query matches everything', () {
      expect(studioMatchesQuery('', ['anything']), isTrue);
    });
  });
}
