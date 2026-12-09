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
    // filter keep applying in the search itself.
    final Settings settings = context.watch<Settings>();
    return RouterDrawerEntry<HotPage>(
      child: ValueListenableBuilder<int>(
        valueListenable: settings.hotWindowNumber,
        builder: (context, number, _) => ValueListenableBuilder<String>(
          valueListenable: settings.hotWindowUnit,
          builder: (context, unit, _) => Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Row(
                  children: [
                    const Text('Hot window:'),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 72,
                      child: TextFormField(
                        key: ValueKey('hot-window-$number'),
                        initialValue: '$number',
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(isDense: true),
                        onFieldSubmitted: (value) {
                          final int? parsed = int.tryParse(value.trim());
                          if (parsed != null && parsed > 0) {
                            settings.hotWindowNumber.value = parsed;
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    DropdownButton<String>(
                      value: unit,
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
                        if (value != null) {
                          settings.hotWindowUnit.value = value;
                        }
                      },
                    ),
                    const Text(' ago'),
                  ],
                ),
              ),
              Expanded(
                child: PostsPage(
                  key: ValueKey('hot-$number-$unit'),
                  params: PostParams(tags: 'order:rank hotwindow:$number$unit'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
