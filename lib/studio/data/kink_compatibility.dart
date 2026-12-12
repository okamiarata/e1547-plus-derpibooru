import 'package:e1547/studio/data/character.dart';

enum KinkLevel { fave, yes, maybe, no }

/// Kinks grouped for tag-style display (§112): Fave/Yes/
/// Maybe/No from the imported/manual `Level: a, b` lines,
/// plus a plain manual list under `Fetishes`. Original
/// names preserved; duplicates across groups keep the
/// strongest (first) group.
Map<String, List<String>> parseKinkGroups(String fetishes) {
  final Map<String, List<String>> groups = {};
  final Set<String> seen = {};
  void add(String group, String names) {
    for (final String raw in names.split(RegExp(r'[,;\n]'))) {
      final String name = raw.trim();
      if (name.isEmpty || !seen.add(name.toLowerCase())) continue;
      (groups[group] ??= []).add(name);
    }
  }

  const Map<String, String> levels = {
    'fave': 'Fave',
    'yes': 'Yes',
    'maybe': 'Maybe',
    'no': 'No',
  };
  for (final String line in fetishes.split('\n')) {
    final int colon = line.indexOf(':');
    final String? group = colon > 0
        ? levels[line.substring(0, colon).trim().toLowerCase()]
        : null;
    if (group != null) {
      add(group, line.substring(colon + 1));
    } else {
      add('Fetishes', line);
    }
  }
  return groups;
}

/// The stored `Level: a, b` text for [groups] (manual tag
/// entry in the character editor, §112).
String formatKinkGroups(Map<String, List<String>> groups) => [
  for (final String group in const ['Fave', 'Yes', 'Maybe', 'No'])
    if ((groups[group] ?? const []).isNotEmpty)
      '$group: ${groups[group]!.join(', ')}',
  if ((groups['Fetishes'] ?? const []).isNotEmpty)
    groups['Fetishes']!.join(', '),
].join('\n');

/// A comma-separated manual kink list as names.
List<String> parseKinkNames(String text) => [
  for (final String raw in text.split(RegExp(r'[,;\n]')))
    if (raw.trim().isNotEmpty) raw.trim(),
];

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
