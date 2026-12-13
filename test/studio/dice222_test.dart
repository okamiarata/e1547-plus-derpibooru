import 'dart:math';

import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Deterministic dice: returns the queued faces (1-based).
class _FakeRandom implements Random {
  _FakeRandom(this.faces);

  final List<int> faces;
  int _index = 0;

  @override
  int nextInt(int max) {
    final int face = faces[_index++];
    assert(face >= 1 && face <= max, 'face out of range');
    return face - 1;
  }

  @override
  bool nextBool() => true;

  @override
  double nextDouble() => 0;
}

void main() {
  group('§222 RPG Dice Roller notation, rolled locally', () {
    test('parses and normalizes the new modifiers', () {
      expect(parseDiceNotation('2d6!').notation, '2d6!');
      expect(parseDiceNotation('2d6!!').notation, '2d6!!');
      expect(parseDiceNotation('2d6!p').notation, '2d6!p');
      expect(parseDiceNotation('2d6!=5').notation, '2d6!=5');
      expect(parseDiceNotation('2d6!<>4').notation, '2d6!<>4');
      expect(parseDiceNotation('d6r').notation, '1d6r');
      expect(parseDiceNotation('d6ro<3').notation, '1d6ro<3');
      expect(parseDiceNotation('2d10u').notation, '2d10u');
      expect(parseDiceNotation('4d6min3').notation, '4d6min3');
      expect(parseDiceNotation('4d6max3').notation, '4d6max3');
      expect(parseDiceNotation('5d10>=8').notation, '5d10>=8');
      expect(parseDiceNotation('4d6>4f<3').notation, '4d6>4f<3');
      expect(parseDiceNotation('4d6sd').notation, '4d6sd');
      expect(parseDiceNotation('5d10!k2').notation, '5d10!kh2');
      // §221 forms still read back the same.
      expect(parseDiceNotation('4d6dl1').notation, '4d6kh3');
      expect(parseDiceNotation('2d20kh1').notation, '2d20kh1');
    });

    test('rejects repeated or malformed modifiers', () {
      expect(() => parseDiceNotation('2d6!!x'), throwsFormatException);
      expect(() => parseDiceNotation('2d6min2min3'), throwsFormatException);
      expect(() => parseDiceNotation('2d6min5max3'), throwsFormatException);
      expect(() => parseDiceNotation('2d6f<3'), throwsFormatException);
      expect(() => parseDiceNotation('2d6kh3'), throwsFormatException);
    });

    test('exploding adds dice, compounding merges them', () {
      final DiceRoll boom = rollDice(
        parseDiceNotation('2d6!'),
        random: _FakeRandom(<int>[4, 6, 6, 2]),
      );
      expect(boom.terms.single.rolls, <int>[4, 6, 6, 2]);
      expect(boom.total, 18);
      expect(boom.summary, contains('6!'));

      final DiceRoll compound = rollDice(
        parseDiceNotation('2d6!!'),
        random: _FakeRandom(<int>[4, 6, 6, 2]),
      );
      expect(compound.terms.single.rolls, <int>[4, 14]);
      expect(compound.total, 18);

      final DiceRoll penetrating = rollDice(
        parseDiceNotation('2d6!p'),
        random: _FakeRandom(<int>[6, 6, 4, 1]),
      );
      expect(penetrating.terms.single.rolls, <int>[6, 5, 3, 1]);
      expect(penetrating.total, 15);
    });

    test('re-roll, unique and min/max', () {
      final DiceRoll rerolled = rollDice(
        parseDiceNotation('2d6r'),
        random: _FakeRandom(<int>[1, 3, 4]),
      );
      expect(rerolled.terms.single.rolls, <int>[4, 3]);

      final DiceRoll once = rollDice(
        parseDiceNotation('1d6ro'),
        random: _FakeRandom(<int>[1, 1]),
      );
      expect(once.total, 1);

      final DiceRoll unique = rollDice(
        parseDiceNotation('2d10u'),
        random: _FakeRandom(<int>[5, 5, 7]),
      );
      expect(unique.terms.single.rolls, <int>[5, 7]);

      final DiceRoll floored = rollDice(
        parseDiceNotation('4d6min3'),
        random: _FakeRandom(<int>[1, 4, 3, 2]),
      );
      expect(floored.terms.single.rolls, <int>[3, 4, 3, 3]);
      expect(floored.total, 13);
    });

    test('success pools count successes minus failures', () {
      final DiceRoll pool = rollDice(
        parseDiceNotation('5d10>=8'),
        random: _FakeRandom(<int>[2, 4, 6, 8, 10]),
      );
      expect(pool.total, 2);
      expect(pool.summary, contains('8*'));

      final DiceRoll withFailures = rollDice(
        parseDiceNotation('4d6>4f<3'),
        random: _FakeRandom(<int>[2, 5, 4, 5]),
      );
      expect(withFailures.total, 1);
    });

    test('keep applies over exploded pool; range unbounded', () {
      final DiceRoll roll = rollDice(
        parseDiceNotation('2d6!kh2'),
        random: _FakeRandom(<int>[6, 3, 5]),
      );
      expect(roll.terms.single.rolls, <int>[6, 3, 5]);
      expect(roll.total, 11);

      final DiceExpression expr = parseDiceNotation('2d6!');
      expect(expr.theoreticalMin, 2);
      expect(expr.theoreticalMax, isNull);
      expect(parseDiceNotation('4d6kh3+2').theoreticalMax, 20);
    });

    test('sort is display only', () {
      final DiceRoll roll = rollDice(
        parseDiceNotation('4d6sd'),
        random: _FakeRandom(<int>[4, 3, 5, 1]),
      );
      expect(roll.terms.single.rolls, <int>[5, 4, 3, 1]);
      expect(roll.total, 13);
    });
  });
}
