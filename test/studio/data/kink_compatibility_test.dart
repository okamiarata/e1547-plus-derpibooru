import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('compare kinks strong possible conflicts', () {
    final a = StudioCharacter(
      name: 'A',
      isNsfw: true,
      nsfwFetishes: 'Fave: Hugs\nYes: Kisses\nMaybe: Dancing',
      nsfwNotAllowed: 'Biting',
    );
    final b = StudioCharacter(
      name: 'B',
      isNsfw: true,
      nsfwFetishes: 'Yes: Hugs\nMaybe: Kisses\nYes: Biting',
    );
    final result = compareKinks(a, b);
    expect(result.strong, ['hugs']);
    expect(result.possible, ['kisses']);
    expect(result.conflicts, ['biting']);
  });
}
