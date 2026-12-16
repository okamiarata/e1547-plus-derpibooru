import 'package:e1547/shared/data/l10n.dart';
import 'dart:math';

import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// §221 Roll a Dice (Fiction drawer, after Missions /
/// Quests), §222 notation model: RPG Dice Roller's
/// modifier notation rolled locally. APIVerve and
/// OpenDice.dev need an API key in an app and Rollful
/// would make every roll depend on the network and its
/// rate limit; a die roll needs no server, no key and
/// no connection.
class RollADicePage extends StatefulWidget {
  const RollADicePage({super.key, this.random});

  /// Test seam for deterministic rolls.
  final Random? random;

  @override
  State<RollADicePage> createState() => _RollADicePageState();
}

class _RollADicePageState extends State<RollADicePage> {
  final TextEditingController _notation = TextEditingController(text: '1d20');
  DiceRoll? _last;
  String? _error;
  final List<DiceRoll> _history = <DiceRoll>[];

  static const List<String> _presets = <String>[
    '1d4',
    '1d6',
    '1d8',
    '1d10',
    '1d12',
    '1d20',
    '1d100',
    '2d20kh1',
    '2d20kl1',
    '4d6kh3',
    '3d6',
    '2d6',
    '2d6!',
    '5d10>=8',
  ];

  static String _presetLabel(String preset) => switch (preset) {
    '2d20kh1' => 'Advantage',
    '2d20kl1' => 'Disadvantage',
    '4d6kh3' => 'Ability 4d6kh3',
    '2d6!' => 'Exploding 2d6!',
    '5d10>=8' => 'Pool 5d10>=8',
    _ => preset,
  };

  @override
  void dispose() {
    _notation.dispose();
    super.dispose();
  }

  void _roll([String? notation]) {
    final String text = notation ?? _notation.text;
    try {
      final DiceRoll roll = rollDice(
        parseDiceNotation(text),
        random: widget.random,
      );
      setState(() {
        _error = null;
        _last = roll;
        _history.insert(0, roll);
        if (_history.length > 50) _history.removeLast();
      });
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final DiceRoll? last = _last;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Roll a Dice'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final String preset in _presets)
                ActionChip(
                  label: Text(_presetLabel(preset)),
                  onPressed: () {
                    _notation.text = preset;
                    _roll(preset);
                  },
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: _notation,
                  decoration: InputDecoration(
                    labelText: 'Dice notation',
                    hintText: '1d20+5, 4d6kh3, 2d6!, 5d10>=8…',
                    errorText: _error,
                    border: const OutlineInputBorder(),
                  ),
                  textInputAction: TextInputAction.go,
                  onSubmitted: (_) => _roll(),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: () => _roll(),
                icon: const Icon(Icons.casino),
                label: Text(context.tr('Roll')),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(context.tr('Notation (RPG Dice Roller style): XdY, d% percentile, +5 / -1 modifiers, kh/kl keep, dh/dl drop, min/max (4d6min3), exploding 2d6! (!! compound, !p penetrating), re-roll d6r / d6ro, unique 2d10u, success pools 5d10>=8 with failures 4d6>4f<3, several terms like 2d6+1d4. Rolled on this device — no account, no key, no connection needed.'),
            style: theme.textTheme.bodySmall,
          ),
          if (last != null) ...<Widget>[
            const SizedBox(height: 20),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: <Widget>[
                    Text(
                      last.expression.notation,
                      style: theme.textTheme.titleMedium,
                    ),
                    Text(
                      '${last.total}',
                      style: theme.textTheme.displayLarge?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (last.isNatural20)
                      Text(context.tr('Natural 20! 🎉'))
                    else if (last.isNatural1)
                      Text(context.tr('Natural 1… 💀')),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: <Widget>[
                        for (final DiceRollTerm term in last.terms)
                          for (int i = 0; i < term.rolls.length; i++)
                            Chip(
                              avatar: Icon(
                                Icons.casino_outlined,
                                size: 18,
                                color: term.kept[i]
                                    ? null
                                    : theme.disabledColor,
                              ),
                              label: Text(
                                '${term.sign < 0 ? '-' : ''}${term.rolls[i]}'
                                '${term.markers[i]} / d${term.term.sides}',
                                style: term.kept[i]
                                    ? null
                                    : TextStyle(
                                        color: theme.disabledColor,
                                        decoration: TextDecoration.lineThrough,
                                      ),
                              ),
                            ),
                        if (last.expression.modifier != 0)
                          Chip(
                            label: Text(
                              last.expression.modifier > 0
                                  ? '+${last.expression.modifier}'
                                  : '${last.expression.modifier}',
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Range ${last.expression.theoreticalMin ?? '-∞'}–'
                      '${last.expression.theoreticalMax ?? '∞'}',
                      style: theme.textTheme.bodySmall,
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: last.summary),
                        );
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(context.tr('Roll copied'))),
                          );
                        }
                      },
                      icon: const Icon(Icons.copy),
                      label: Text(context.tr('Copy roll')),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (_history.length > 1) ...<Widget>[
            const SizedBox(height: 20),
            Row(
              children: <Widget>[
                Text(context.tr('History'), style: theme.textTheme.titleMedium),
                const Spacer(),
                TextButton(
                  onPressed: () => setState(() {
                    _history.clear();
                    _last = null;
                  }),
                  child: Text(context.tr('Clear')),
                ),
              ],
            ),
            for (final DiceRoll roll in _history.skip(1))
              ListTile(
                dense: true,
                leading: const Icon(Icons.casino_outlined),
                title: Text(roll.summary),
                subtitle: Text(TimeOfDay.fromDateTime(roll.at).format(context)),
                trailing: Text(
                  '${roll.total}',
                  style: theme.textTheme.titleMedium,
                ),
                onTap: () {
                  _notation.text = roll.expression.notation;
                  _roll(roll.expression.notation);
                },
              ),
          ],
        ],
      ),
    );
  }
}
