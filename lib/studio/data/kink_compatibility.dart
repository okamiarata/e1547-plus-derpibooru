import 'package:e1547/studio/data/character.dart';

enum KinkLevel { fave, yes, maybe, no }

Map<String, KinkLevel> parseKinks(StudioCharacter character) {
  final Map<String, KinkLevel> result = {};
  void add(String names, KinkLevel level) {
    for (final String raw in names.split(RegExp(r'[,\n;]'))) {
      final String name = raw.trim();
      if (name.isNotEmpty) result[name.toLowerCase()] = level;
    }
  }

  for (final String line in character.nsfwFetishes.split('\n')) {
    final int colon = line.indexOf(':');
    if (colon <= 0) continue;
    final String key = line.substring(0, colon).trim().toLowerCase();
    final String rest = line.substring(colon + 1);
    switch (key) {
      case 'fave':
        add(rest, KinkLevel.fave);
      case 'yes':
        add(rest, KinkLevel.yes);
      case 'maybe':
        add(rest, KinkLevel.maybe);
      case 'no':
        add(rest, KinkLevel.no);
    }
  }
  add(character.nsfwNotAllowed, KinkLevel.no);
  return result;
}

class KinkCompatibility {
  const KinkCompatibility({
    required this.strong,
    required this.possible,
    required this.conflicts,
  });

  final List<String> strong;
  final List<String> possible;
  final List<String> conflicts;
}

KinkCompatibility compareKinks(StudioCharacter a, StudioCharacter b) {
  final Map<String, KinkLevel> ka = parseKinks(a);
  final Map<String, KinkLevel> kb = parseKinks(b);
  final List<String> strong = [];
  final List<String> possible = [];
  final List<String> conflicts = [];
  bool positive(KinkLevel? l) => l == KinkLevel.fave || l == KinkLevel.yes;
  for (final String name in ka.keys) {
    final KinkLevel? la = ka[name];
    final KinkLevel? lb = kb[name];
    if (lb == null) continue;
    if (positive(la) && positive(lb)) {
      strong.add(name);
    } else if ((positive(la) && lb == KinkLevel.no) ||
        (positive(lb) && la == KinkLevel.no)) {
      conflicts.add(name);
    } else if (la == KinkLevel.maybe || lb == KinkLevel.maybe) {
      possible.add(name);
    }
  }
  strong.sort();
  possible.sort();
  conflicts.sort();
  return KinkCompatibility(
    strong: strong,
    possible: possible,
    conflicts: conflicts,
  );
}
