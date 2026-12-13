import 'dart:math';

/// §221 Roll a Dice (Fiction), §222 notation model.
///
/// Okami suggested APIVerve, OpenDice.dev, RPG Dice Roller
/// and Rollful. APIVerve and OpenDice.dev need an API key
/// for app integration; Rollful needs no key but every roll
/// would depend on the network, its rate limit and its
/// uptime (its own docs recommend the local package when
/// the roll can happen where the code runs). RPG Dice
/// Roller is a JavaScript library, so it cannot be dropped
/// into this Dart app directly, but its notation is the
/// richest and best documented of the four. §222 therefore
/// keeps the roller local (Random.secure, offline, no key,
/// no account, nothing leaves the device) and speaks the
/// RPG Dice Roller modifier notation: XdY (dY = 1dY),
/// d% = d100, min/max, exploding / compounding /
/// penetrating (!, !!, !p) with compare points, re-roll
/// (r / ro), unique (u / uo), keep/drop (kh/kl/dh/dl,
/// combinable), target success / failure pools
/// (5d10>=8, 4d6>4f<3), critical markers (cs/cf) and
/// sorting (s/sa/sd), plus multi-term expressions and
/// flat modifiers. Modifier order follows RPG Dice
/// Roller: min, max, explode, re-roll, unique, keep, drop,
/// target/failure, critical markers, sort.
class DiceCompare {
  const DiceCompare(this.operator, this.value);

  /// One of =, <>, <, >, <=, >=.
  final String operator;
  final int value;

  bool matches(int roll) => switch (operator) {
    '=' => roll == value,
    '<>' => roll != value,
    '<' => roll < value,
    '>' => roll > value,
    '<=' => roll <= value,
    '>=' => roll >= value,
    _ => false,
  };

  String get notation => '$operator$value';
}

class DiceTerm {
  const DiceTerm({
    required this.count,
    required this.sides,
    this.keepHighest,
    this.keepLowest,
    this.dropHighest,
    this.dropLowest,
    this.minValue,
    this.maxValue,
    this.explode,
    this.compound = false,
    this.penetrating = false,
    this.reroll,
    this.rerollOnce = false,
    this.unique,
    this.uniqueOnce = false,
    this.target,
    this.failure,
    this.criticalSuccess,
    this.criticalFailure,
    this.sortDescending,
  });

  final int count;
  final int sides;
  final int? keepHighest;
  final int? keepLowest;
  final int? dropHighest;
  final int? dropLowest;
  final int? minValue;
  final int? maxValue;

  /// Explode compare point, or null when not exploding.
  final DiceCompare? explode;
  final bool compound;
  final bool penetrating;

  /// Re-roll compare point, or null.
  final DiceCompare? reroll;
  final bool rerollOnce;

  /// Unique compare point, or null.
  final DiceCompare? unique;
  final bool uniqueOnce;

  /// Target success / failure compare points (dice pool).
  final DiceCompare? target;
  final DiceCompare? failure;
  final DiceCompare? criticalSuccess;
  final DiceCompare? criticalFailure;

  /// null = unsorted, false = ascending, true = descending.
  final bool? sortDescending;

  bool get isPool => target != null;

  String get notation {
    final StringBuffer out = StringBuffer('${count}d$sides');
    if (minValue != null) out.write('min$minValue');
    if (maxValue != null) out.write('max$maxValue');
    if (explode != null) {
      out.write(compound ? '!!' : '!');
      if (penetrating) out.write('p');
      // The default compare point (equal to the highest
      // face) is written bare, as in RPG Dice Roller.
      if (!(explode!.operator == '=' && explode!.value == sides)) {
        out.write(explode!.notation);
      }
    }
    if (reroll != null) {
      out.write(rerollOnce ? 'ro' : 'r');
      if (!(reroll!.operator == '=' && reroll!.value == 1)) {
        out.write(reroll!.notation);
      }
    }
    if (unique != null) {
      out.write(uniqueOnce ? 'uo' : 'u');
      // The default unique compare point matches everything.
      if (!(unique!.operator == '>=' && unique!.value == 0)) {
        out.write(unique!.notation);
      }
    }
    if (keepHighest != null) out.write('kh$keepHighest');
    if (keepLowest != null) out.write('kl$keepLowest');
    if (dropHighest != null) out.write('dh$dropHighest');
    if (dropLowest != null) out.write('dl$dropLowest');
    if (target != null) out.write(target!.notation);
    if (failure != null) out.write('f${failure!.notation}');
    if (criticalSuccess != null) {
      out.write('cs');
      if (!(criticalSuccess!.operator == '=' &&
          criticalSuccess!.value == sides)) {
        out.write(criticalSuccess!.notation);
      }
    }
    if (criticalFailure != null) {
      out.write('cf');
      if (!(criticalFailure!.operator == '=' && criticalFailure!.value == 1)) {
        out.write(criticalFailure!.notation);
      }
    }
    if (sortDescending != null) {
      out.write(sortDescending! ? 'sd' : 'sa');
    }
    return out.toString();
  }
}

class DiceExpression {
  const DiceExpression({required this.terms, required this.modifier});

  /// Signed terms: (sign, term); sign is +1 or -1.
  final List<(int, DiceTerm)> terms;
  final int modifier;

  String get notation {
    final StringBuffer out = StringBuffer();
    for (int i = 0; i < terms.length; i++) {
      final (int sign, DiceTerm term) = terms[i];
      if (i == 0) {
        if (sign < 0) out.write('-');
      } else {
        out.write(sign < 0 ? '-' : '+');
      }
      out.write(term.notation);
    }
    if (modifier != 0) {
      out.write(modifier > 0 ? '+$modifier' : '$modifier');
    }
    return out.toString();
  }

  /// Theoretical range, or null on the unbounded side of
  /// an exploding term (the roller caps explosions, but
  /// the notation itself has no finite bound).
  int? get theoreticalMin => _bound(maximum: false);
  int? get theoreticalMax => _bound(maximum: true);

  int? _bound({required bool maximum}) {
    int total = modifier;
    for (final (int sign, DiceTerm term) in terms) {
      final bool unboundedSide = maximum ? sign > 0 : sign < 0;
      if (term.explode != null && unboundedSide) return null;
      total += sign * _termBound(term, maximum: maximum == (sign > 0));
    }
    return total;
  }

  int _termBound(DiceTerm term, {required bool maximum}) {
    if (term.isPool) {
      // Successes minus failures over the initial dice;
      // explosions can add more (handled as unbounded).
      if (!maximum && term.failure == null) return 0;
      if (maximum && term.failure != null) return term.count;
      return maximum ? term.count : -term.count;
    }
    int low = term.minValue ?? 1;
    int high = term.maxValue ?? term.sides;
    if (low < 1) low = 1;
    if (high > term.sides) high = term.sides;
    if (term.reroll != null && !term.rerollOnce) {
      // A repeated re-roll never settles on a matching
      // face (unless every face matches, capped in code).
      final List<int> faces = <int>[
        for (int face = low; face <= high; face++)
          if (!term.reroll!.matches(face)) face,
      ];
      if (faces.isNotEmpty) {
        low = faces.first;
        high = faces.last;
      }
    }
    int kept = term.count;
    if (term.keepHighest != null && term.keepHighest! < kept) {
      kept = term.keepHighest!;
    }
    if (term.keepLowest != null && term.keepLowest! < kept) {
      kept = term.keepLowest!;
    }
    kept -= (term.dropHighest ?? 0) + (term.dropLowest ?? 0);
    if (kept < 0) kept = 0;
    return kept * (maximum ? high : low);
  }
}

class DiceRollTerm {
  const DiceRollTerm({
    required this.sign,
    required this.term,
    required this.rolls,
    required this.kept,
    required this.markers,
  });

  final int sign;
  final DiceTerm term;

  /// Every die that counts or was dropped, in roll order
  /// (effective values: min/max, penetrating -1 and
  /// compounded explosions already applied).
  final List<int> rolls;

  /// Parallel to [rolls]: whether that die counted.
  final List<bool> kept;

  /// Parallel to [rolls]: RPG Dice Roller style flags
  /// (!, !!, !p, ^, v, *, _, **, __), possibly empty.
  final List<String> markers;

  int get subtotal {
    int total = 0;
    for (int i = 0; i < rolls.length; i++) {
      if (!kept[i]) continue;
      if (term.isPool) {
        if (term.target!.matches(rolls[i])) total += 1;
        if (term.failure != null && term.failure!.matches(rolls[i])) {
          total -= 1;
        }
      } else {
        total += rolls[i];
      }
    }
    return sign * total;
  }
}

class DiceRoll {
  const DiceRoll({
    required this.expression,
    required this.terms,
    required this.total,
    required this.at,
  });

  final DiceExpression expression;
  final List<DiceRollTerm> terms;
  final int total;
  final DateTime at;

  /// A single kept d20 showing 20 / 1, for crit callouts.
  bool get isNatural20 => _singleD20 == 20;
  bool get isNatural1 => _singleD20 == 1;

  int? get _singleD20 {
    if (terms.length != 1) return null;
    final DiceRollTerm term = terms.single;
    if (term.term.sides != 20 || term.term.isPool) return null;
    final List<int> keptRolls = <int>[
      for (int i = 0; i < term.rolls.length; i++)
        if (term.kept[i]) term.rolls[i],
    ];
    return keptRolls.length == 1 ? keptRolls.single : null;
  }

  String get summary {
    final String dice = terms
        .map((DiceRollTerm t) {
          final String rolls = <String>[
            for (int i = 0; i < t.rolls.length; i++)
              '${t.rolls[i]}${t.markers[i]}${t.kept[i] ? '' : 'd'}',
          ].join(', ');
          return '[$rolls]${t.sign < 0 ? ' (subtracted)' : ''}';
        })
        .join(' ');
    final int mod = expression.modifier;
    final String modText = mod == 0 ? '' : (mod > 0 ? ' + $mod' : ' - ${-mod}');
    return '${expression.notation}: $dice$modText = $total';
  }
}

final RegExp _basePattern = RegExp(r'^(\d*)d(\d+|%)');
final RegExp _comparePattern = RegExp(r'^(<=|>=|<>|!=|=|<|>)(\d+)');
final RegExp _numberPattern = RegExp(r'^\d+');

/// Parses dice notation. Throws [FormatException] with a
/// user-readable message on anything it cannot roll.
DiceExpression parseDiceNotation(String input) {
  final String compact = input.replaceAll(RegExp(r'\s+'), '').toLowerCase();
  if (compact.isEmpty) {
    throw const FormatException('Write a roll like 1d20, 3d6+5 or 4d6kh3.');
  }
  // Split into signed chunks: 2d6+1d4-2 -> +2d6, +1d4, -2.
  // Compare points never contain + or - in this grammar.
  final List<String> chunks = <String>[];
  final StringBuffer current = StringBuffer();
  for (int i = 0; i < compact.length; i++) {
    final String ch = compact[i];
    if ((ch == '+' || ch == '-') && i > 0) {
      chunks.add(current.toString());
      current.clear();
    }
    current.write(ch);
  }
  chunks.add(current.toString());

  final List<(int, DiceTerm)> terms = <(int, DiceTerm)>[];
  int modifier = 0;
  for (final String chunk in chunks) {
    int sign = 1;
    String body = chunk;
    if (body.startsWith('+')) {
      body = body.substring(1);
    } else if (body.startsWith('-')) {
      sign = -1;
      body = body.substring(1);
    }
    if (body.isEmpty) {
      throw FormatException('"$input" is not dice notation I can roll.');
    }
    final int? constant = int.tryParse(body);
    if (constant != null) {
      modifier += sign * constant;
      continue;
    }
    terms.add((sign, _parseTerm(body, chunk)));
  }
  if (terms.isEmpty) {
    throw const FormatException(
      'That is just a number — add dice, like 1d20+5.',
    );
  }
  if (modifier < -10000 || modifier > 10000) {
    throw const FormatException(
      'The modifier must stay within -10000 and 10000.',
    );
  }
  return DiceExpression(terms: terms, modifier: modifier);
}

DiceTerm _parseTerm(String body, String chunk) {
  FormatException bad() => FormatException(
    '"$chunk" is not dice notation. Try 1d20, 3d6+5, 4d6kh3, '
    '2d6! or 5d10>=8.',
  );
  final RegExpMatch? base = _basePattern.firstMatch(body);
  if (base == null) throw bad();
  final int count = base.group(1)!.isEmpty ? 1 : int.parse(base.group(1)!);
  final int sides = base.group(2) == '%' ? 100 : int.parse(base.group(2)!);
  if (count < 1 || count > 100) {
    throw const FormatException('Roll between 1 and 100 dice at a time.');
  }
  if (sides < 2 || sides > 1000) {
    throw const FormatException('A die needs between 2 and 1000 sides.');
  }
  String rest = body.substring(base.end);

  int? keepHighest;
  int? keepLowest;
  int? dropHighest;
  int? dropLowest;
  int? minValue;
  int? maxValue;
  DiceCompare? explode;
  bool compound = false;
  bool penetrating = false;
  DiceCompare? reroll;
  bool rerollOnce = false;
  DiceCompare? unique;
  bool uniqueOnce = false;
  DiceCompare? target;
  DiceCompare? failure;
  DiceCompare? criticalSuccess;
  DiceCompare? criticalFailure;
  bool? sortDescending;
  final Set<String> seen = <String>{};

  void once(String name) {
    if (!seen.add(name)) {
      throw FormatException('"$chunk" repeats the $name modifier.');
    }
  }

  int takeNumber(String name) {
    final RegExpMatch? match = _numberPattern.firstMatch(rest);
    if (match == null) {
      throw FormatException('"$chunk": $name needs a number, like ${name}3.');
    }
    rest = rest.substring(match.end);
    return int.parse(match.group(0)!);
  }

  DiceCompare? takeCompare() {
    final RegExpMatch? match = _comparePattern.firstMatch(rest);
    if (match == null) return null;
    rest = rest.substring(match.end);
    String op = match.group(1)!;
    if (op == '!=') op = '<>';
    final int value = int.parse(match.group(2)!);
    if (value > 10000) {
      throw FormatException('"$chunk": compare points stay within 10000.');
    }
    return DiceCompare(op, value);
  }

  while (rest.isNotEmpty) {
    if (rest.startsWith('min')) {
      once('min');
      rest = rest.substring(3);
      minValue = takeNumber('min');
    } else if (rest.startsWith('max')) {
      once('max');
      rest = rest.substring(3);
      maxValue = takeNumber('max');
    } else if (rest.startsWith('!!') || rest.startsWith('!')) {
      once('explode');
      compound = rest.startsWith('!!');
      rest = rest.substring(compound ? 2 : 1);
      if (rest.startsWith('p')) {
        penetrating = true;
        rest = rest.substring(1);
      }
      // A compare point right after ! belongs to the
      // explosion (2d6!=5 explodes on 5), as in RPG Dice
      // Roller; use <> for not-equal there.
      explode = takeCompare() ?? DiceCompare('=', sides);
    } else if (rest.startsWith('ro') || rest.startsWith('r')) {
      once('re-roll');
      rerollOnce = rest.startsWith('ro');
      rest = rest.substring(rerollOnce ? 2 : 1);
      reroll = takeCompare() ?? const DiceCompare('=', 1);
    } else if (rest.startsWith('uo') || rest.startsWith('u')) {
      once('unique');
      uniqueOnce = rest.startsWith('uo');
      rest = rest.substring(uniqueOnce ? 2 : 1);
      unique = takeCompare() ?? const DiceCompare('>=', 0);
    } else if (rest.startsWith('kh') || rest.startsWith('kl')) {
      final bool highest = rest.startsWith('kh');
      once(highest ? 'keep highest' : 'keep lowest');
      rest = rest.substring(2);
      final int n = takeNumber(highest ? 'kh' : 'kl');
      if (highest) {
        keepHighest = n;
      } else {
        keepLowest = n;
      }
    } else if (rest.startsWith('dh') || rest.startsWith('dl')) {
      final bool highest = rest.startsWith('dh');
      once(highest ? 'drop highest' : 'drop lowest');
      rest = rest.substring(2);
      final int n = takeNumber(highest ? 'dh' : 'dl');
      if (highest) {
        dropHighest = n;
      } else {
        dropLowest = n;
      }
    } else if (rest.startsWith('k')) {
      once('keep highest');
      rest = rest.substring(1);
      keepHighest = takeNumber('k');
    } else if (rest.startsWith('d') &&
        rest.length > 1 &&
        _numberPattern.hasMatch(rest.substring(1))) {
      once('drop lowest');
      rest = rest.substring(1);
      dropLowest = takeNumber('d');
    } else if (rest.startsWith('cs')) {
      once('critical success');
      rest = rest.substring(2);
      criticalSuccess = takeCompare() ?? DiceCompare('=', sides);
    } else if (rest.startsWith('cf')) {
      once('critical failure');
      rest = rest.substring(2);
      criticalFailure = takeCompare() ?? const DiceCompare('=', 1);
    } else if (rest.startsWith('sa') || rest.startsWith('sd')) {
      once('sort');
      sortDescending = rest.startsWith('sd');
      rest = rest.substring(2);
    } else if (rest.startsWith('s')) {
      once('sort');
      sortDescending = false;
      rest = rest.substring(1);
    } else if (rest.startsWith('f') && target != null) {
      once('failure');
      rest = rest.substring(1);
      failure = takeCompare();
      if (failure == null) {
        throw FormatException(
          '"$chunk": failure needs a compare point, like f<3.',
        );
      }
    } else if (_comparePattern.hasMatch(rest)) {
      once('target');
      target = takeCompare();
    } else {
      throw bad();
    }
  }

  if (minValue != null && (minValue < 0 || minValue > 1000)) {
    throw FormatException('"$chunk": min stays within 0 and 1000.');
  }
  if (maxValue != null && (maxValue < 0 || maxValue > 1000)) {
    throw FormatException('"$chunk": max stays within 0 and 1000.');
  }
  if (minValue != null && maxValue != null && minValue > maxValue) {
    throw FormatException('"$chunk": min cannot be above max.');
  }
  for (final (String name, int? n) in <(String, int?)>[
    ('keep', keepHighest),
    ('keep', keepLowest),
  ]) {
    if (n != null && (n < 1 || n > count)) {
      throw FormatException(
        '"$chunk" keeps $n of $count dice — $name between 1 and $count.',
      );
    }
  }
  for (final int? n in <int?>[dropHighest, dropLowest]) {
    if (n != null && (n < 0 || n > count)) {
      throw FormatException(
        '"$chunk" drops $n of $count dice — drop between 0 and $count.',
      );
    }
  }
  // A lone drop reads back as the equivalent keep, as
  // before §222 (4d6dl1 -> 4d6kh3). Combined keep+drop
  // stays as written; both apply to the whole pool.
  if (keepHighest == null && keepLowest == null) {
    if (dropLowest != null && dropHighest == null) {
      keepHighest = count - dropLowest;
      dropLowest = null;
      if (keepHighest < 1) {
        throw FormatException(
          '"$chunk" keeps $keepHighest of $count dice — keep at least 1.',
        );
      }
    } else if (dropHighest != null && dropLowest == null) {
      keepLowest = count - dropHighest;
      dropHighest = null;
      if (keepLowest < 1) {
        throw FormatException(
          '"$chunk" keeps $keepLowest of $count dice — keep at least 1.',
        );
      }
    }
  }

  return DiceTerm(
    count: count,
    sides: sides,
    keepHighest: keepHighest,
    keepLowest: keepLowest,
    dropHighest: dropHighest,
    dropLowest: dropLowest,
    minValue: minValue,
    maxValue: maxValue,
    explode: explode,
    compound: compound,
    penetrating: penetrating,
    reroll: reroll,
    rerollOnce: rerollOnce,
    unique: unique,
    uniqueOnce: uniqueOnce,
    target: target,
    failure: failure,
    criticalSuccess: criticalSuccess,
    criticalFailure: criticalFailure,
    sortDescending: sortDescending,
  );
}

/// Rolls [expression]. [random] is a test seam; production
/// uses [Random.secure].
DiceRoll rollDice(DiceExpression expression, {Random? random}) {
  final Random rng = random ?? Random.secure();
  final List<DiceRollTerm> rolled = <DiceRollTerm>[];
  int total = expression.modifier;
  for (final (int sign, DiceTerm term) in expression.terms) {
    final DiceRollTerm rollTerm = _rollTerm(sign, term, rng);
    rolled.add(rollTerm);
    total += rollTerm.subtotal;
  }
  return DiceRoll(
    expression: expression,
    terms: rolled,
    total: total,
    at: DateTime.now(),
  );
}

/// Explosion / re-roll / unique iteration cap per die, so
/// a compare point matching every face cannot loop.
const int _iterationCap = 100;

DiceRollTerm _rollTerm(int sign, DiceTerm term, Random rng) {
  int rollOne() => rng.nextInt(term.sides) + 1;
  int clampValue(int value) {
    int out = value;
    if (term.minValue != null && out < term.minValue!) out = term.minValue!;
    if (term.maxValue != null && out > term.maxValue!) out = term.maxValue!;
    return out;
  }

  final List<int> rolls = <int>[];
  final List<String> markers = <String>[];

  for (int die = 0; die < term.count; die++) {
    final int raw = rollOne();
    int value = clampValue(raw);
    String marker = value > raw
        ? '^'
        : value < raw
        ? 'v'
        : '';
    if (term.explode == null) {
      rolls.add(value);
      markers.add(marker);
      continue;
    }
    // Exploding family. The compare point tests the
    // (min/max adjusted) value; extra dice are raw, with
    // penetrating extras counting one less.
    final String bang = term.compound
        ? (term.penetrating ? '!!p' : '!!')
        : (term.penetrating ? '!p' : '!');
    if (term.compound) {
      int compounded = value;
      int lastRaw = raw;
      int lastValue = value;
      int iterations = 0;
      while (term.explode!.matches(lastValue) && iterations < _iterationCap) {
        iterations++;
        lastRaw = rollOne();
        lastValue = term.penetrating ? lastRaw - 1 : lastRaw;
        compounded += lastValue;
        // Penetrating chains test the raw face; plain
        // compounding tests the extra die itself.
        if (term.penetrating) lastValue = lastRaw;
      }
      rolls.add(compounded);
      markers.add(iterations > 0 ? bang : marker);
    } else {
      rolls.add(value);
      markers.add(term.explode!.matches(value) ? bang : marker);
      int lastValue = value;
      int iterations = 0;
      while (term.explode!.matches(lastValue) && iterations < _iterationCap) {
        iterations++;
        final int extraRaw = rollOne();
        final int extraValue = term.penetrating ? extraRaw - 1 : extraRaw;
        rolls.add(extraValue);
        markers.add(term.explode!.matches(extraRaw) ? bang : '');
        lastValue = extraRaw;
      }
    }
  }

  // Re-roll (order 4): matching dice are thrown again,
  // previous faces disregarded.
  if (term.reroll != null) {
    for (int i = 0; i < rolls.length; i++) {
      int iterations = 0;
      while (term.reroll!.matches(rolls[i]) && iterations < _iterationCap) {
        iterations++;
        rolls[i] = rollOne();
        markers[i] = '';
        if (term.rerollOnce) break;
      }
    }
  }

  // Unique (order 5): duplicates matching the compare
  // point are thrown again.
  if (term.unique != null) {
    for (int i = 0; i < rolls.length; i++) {
      int iterations = 0;
      bool duplicate() =>
          term.unique!.matches(rolls[i]) && rolls.indexOf(rolls[i]) != i;
      while (duplicate() && iterations < _iterationCap) {
        iterations++;
        rolls[i] = rollOne();
        markers[i] = '';
        if (term.uniqueOnce) break;
      }
    }
  }

  // Keep (order 6) then drop (order 7), both over the
  // whole pool including exploded dice.
  final List<bool> kept = List<bool>.filled(rolls.length, true);
  List<int> orderByValue() =>
      List<int>.generate(rolls.length, (int i) => i)
        ..sort((int a, int b) => rolls[a].compareTo(rolls[b]));
  if (term.keepHighest != null || term.keepLowest != null) {
    final List<int> order = orderByValue();
    final Set<int> keepIndexes = <int>{};
    if (term.keepHighest != null) {
      final int n = min(term.keepHighest!, rolls.length);
      keepIndexes.addAll(order.sublist(rolls.length - n));
    }
    if (term.keepLowest != null) {
      final int n = min(term.keepLowest!, rolls.length);
      keepIndexes.addAll(order.sublist(0, n));
    }
    // With both kh and kl, a die must satisfy both ends
    // only when they overlap; RPG Dice Roller applies a
    // single keep modifier, so union is the honest read.
    for (int i = 0; i < rolls.length; i++) {
      kept[i] = keepIndexes.contains(i);
    }
  }
  if (term.dropHighest != null || term.dropLowest != null) {
    final List<int> order = orderByValue();
    final Set<int> dropIndexes = <int>{};
    if (term.dropHighest != null) {
      final int n = min(term.dropHighest!, rolls.length);
      dropIndexes.addAll(order.sublist(rolls.length - n));
    }
    if (term.dropLowest != null) {
      final int n = min(term.dropLowest!, rolls.length);
      dropIndexes.addAll(order.sublist(0, n));
    }
    for (final int i in dropIndexes) {
      kept[i] = false;
    }
  }

  // Target / failure and critical markers (orders 8-10).
  for (int i = 0; i < rolls.length; i++) {
    if (term.target != null && term.target!.matches(rolls[i])) {
      markers[i] = '${markers[i]}*';
    }
    if (term.failure != null && term.failure!.matches(rolls[i])) {
      markers[i] = '${markers[i]}_';
    }
    if (term.criticalSuccess != null &&
        term.criticalSuccess!.matches(rolls[i])) {
      markers[i] = '${markers[i]}**';
    }
    if (term.criticalFailure != null &&
        term.criticalFailure!.matches(rolls[i])) {
      markers[i] = '${markers[i]}__';
    }
  }

  // Sort (order 11) for display only.
  if (term.sortDescending != null) {
    final List<int> order = orderByValue();
    final List<int> sorted = term.sortDescending!
        ? order.reversed.toList()
        : order;
    return DiceRollTerm(
      sign: sign,
      term: term,
      rolls: <int>[for (final int i in sorted) rolls[i]],
      kept: <bool>[for (final int i in sorted) kept[i]],
      markers: <String>[for (final int i in sorted) markers[i]],
    );
  }

  return DiceRollTerm(
    sign: sign,
    term: term,
    rolls: rolls,
    kept: kept,
    markers: markers,
  );
}
