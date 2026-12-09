import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

class HotPage extends StatelessWidget {
  const HotPage({super.key});

  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    if (!isPhilomenaHost(client.identity.host)) {
      return const RouterDrawerEntry<HotPage>(
        child: PostsPage(params: PostParams(tags: 'order:rank')),
      );
    }
    // Philomena Hot (Derpibooru/Tantabus/Furbooru): Wilson
    // score within a configurable first-seen window, default
    // 30 years. The Everything filter and the local NSFW
    // filter keep applying in the search itself. The window
    // control is a PostsPage header so it lives inside the
    // scaffold, below the app bar, in the Gallery chip style
    // (Okami, 2026-12-09: it used to wrap the page and render
    // huge over the status bar).
    final Settings settings = context.watch<Settings>();
    return RouterDrawerEntry<HotPage>(
      child: ValueListenableBuilder<int>(
        valueListenable: settings.hotWindowNumber,
        builder: (context, number, _) => ValueListenableBuilder<String>(
          valueListenable: settings.hotWindowUnit,
          builder: (context, unit, _) => PostsPage(
            key: ValueKey('hot-$number-$unit'),
            params: PostParams(tags: 'order:rank hotwindow:$number$unit'),
            header: HotWindowBar(
              number: number,
              unit: unit,
              onNumber: (value) => settings.hotWindowNumber.value = value,
              onUnit: (value) => settings.hotWindowUnit.value = value,
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact Hot window control in the Gallery chip language:
/// flame icon, label, number field and unit selector on one
/// horizontally scrollable row, themed by the active scheme.
class HotWindowBar extends StatelessWidget {
  const HotWindowBar({
    super.key,
    required this.number,
    required this.unit,
    required this.onNumber,
    required this.onUnit,
  });

  final int number;
  final String unit;
  final ValueChanged<int> onNumber;
  final ValueChanged<String> onUnit;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TextStyle labelStyle =
        theme.textTheme.labelLarge ?? const TextStyle();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          Icon(
            Icons.local_fire_department,
            size: 18,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(width: 8),
          Text('Hot window', style: labelStyle),
          const SizedBox(width: 12),
          SizedBox(
            width: 64,
            child: TextFormField(
              key: ValueKey('hot-window-$number'),
              initialValue: '$number',
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
              onFieldSubmitted: (value) {
                final int? parsed = int.tryParse(value.trim());
                if (parsed != null && parsed > 0) onNumber(parsed);
              },
            ),
          ),
          const SizedBox(width: 8),
          DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: unit,
              isDense: true,
              style: theme.textTheme.bodyMedium,
              borderRadius: BorderRadius.circular(12),
              items: [
                for (final String option in const [
                  'years',
                  'months',
                  'weeks',
                  'hours',
                  'minutes',
                ])
                  DropdownMenuItem(value: option, child: Text(option)),
              ],
              onChanged: (value) {
                if (value != null) onUnit(value);
              },
            ),
          ),
          const SizedBox(width: 4),
          Text('ago', style: labelStyle),
        ],
      ),
    );
  }
}
