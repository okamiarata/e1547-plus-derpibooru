import 'dart:math';

import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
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
  group('§221 dice notation (APIVerve formats, rolled locally)', () {
    test('parses XdY, dY, d%, modifiers and spaces', () {
      expect(parseDiceNotation('3d6+5').notation, '3d6+5');
      expect(parseDiceNotation('d20').notation, '1d20');
      expect(parseDiceNotation('d%').notation, '1d100');
      expect(parseDiceNotation('1d20 + 5').notation, '1d20+5');
      expect(parseDiceNotation('2d8-1').notation, '2d8-1');
      expect(parseDiceNotation('2d6+1d4').notation, '2d6+1d4');
    });

    test('keep/drop suffixes normalize to kh/kl', () {
      expect(parseDiceNotation('4d6kh3').notation, '4d6kh3');
      expect(parseDiceNotation('4d6dl1').notation, '4d6kh3');
      expect(parseDiceNotation('2d20k1').notation, '2d20kh1');
      expect(parseDiceNotation('2d20d1').notation, '2d20kh1');
      expect(parseDiceNotation('2d20kl1').notation, '2d20kl1');
      expect(parseDiceNotation('4d6dh1').notation, '4d6kl3');
    });

    test('rejects nonsense with a readable message', () {
      expect(() => parseDiceNotation(''), throwsFormatException);
      expect(() => parseDiceNotation('banana'), throwsFormatException);
      expect(() => parseDiceNotation('5'), throwsFormatException);
      expect(() => parseDiceNotation('0d6'), throwsFormatException);
      expect(() => parseDiceNotation('1d1'), throwsFormatException);
      expect(() => parseDiceNotation('2d6kh3'), throwsFormatException);
      expect(() => parseDiceNotation('1d20+10001'), throwsFormatException);
    });

    test('rolls, keeps highest and applies the modifier', () {
      final DiceRoll roll = rollDice(
        parseDiceNotation('4d6kh3+2'),
        random: _FakeRandom(<int>[6, 1, 4, 4]),
      );
      expect(roll.total, 16);
      expect(roll.terms.single.kept, <bool>[true, false, true, true]);
      expect(roll.summary, contains('= 16'));
    });

    test('advantage and natural 20 / 1', () {
      final DiceRoll adv = rollDice(
        parseDiceNotation('2d20kh1'),
        random: _FakeRandom(<int>[3, 20]),
      );
      expect(adv.total, 20);
      expect(adv.isNatural20, isTrue);
      final DiceRoll dis = rollDice(
        parseDiceNotation('2d20kl1'),
        random: _FakeRandom(<int>[1, 17]),
      );
      expect(dis.total, 1);
      expect(dis.isNatural1, isTrue);
    });

    test('theoretical range accounts for keep and modifier', () {
      final DiceExpression expr = parseDiceNotation('4d6kh3+2');
      expect(expr.theoreticalMin, 5);
      expect(expr.theoreticalMax, 20);
    });
  });

  testWidgets('§221 Roll a Dice page rolls a preset', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: RollADicePage(random: _FakeRandom(<int>[17]))),
    );
    await tester.tap(find.text('Roll'));
    await tester.pump();
    expect(find.text('17'), findsWidgets);
    expect(find.text('Roll a Dice'), findsOneWidget);
  });
}
