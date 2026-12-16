import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

class KinkCompatibilityPage extends StatefulWidget {
  const KinkCompatibilityPage({
    super.key,
    required this.character,
    required this.repository,
  });

  final StudioCharacter character;
  final CharacterRepository repository;

  @override
  State<KinkCompatibilityPage> createState() => _KinkCompatibilityPageState();
}

class _KinkCompatibilityPageState extends State<KinkCompatibilityPage> {
  StudioCharacter? _other;

  @override
  Widget build(BuildContext context) {
    if (context.watch<Settings>().hideNsfwPublished.value) {
      return Scaffold(
        appBar: DefaultAppBar(title: Text(context.tr('Kink compatibility'))),
        body: Center(child: Text(context.tr('NSFW is hidden in Settings.'))),
      );
    }
    return Scaffold(
      appBar: DefaultAppBar(title: Text(context.tr('Kink compatibility'))),
      body: FutureBuilder<List<StudioCharacter>>(
        future: widget.repository.all(),
        builder: (context, snapshot) {
          final List<StudioCharacter> others = (snapshot.data ?? const [])
              .where((c) => c.id != widget.character.id && c.isNsfw)
              .toList();
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: HexagonalLoadingIndicator());
          }
          if (others.isEmpty) {
            return Center(
              child: Text(context.tr('No other NSFW characters with kinks saved.')),
            );
          }
          final KinkCompatibility? result = _other == null
              ? null
              : compareKinks(widget.character, _other!);
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'Compare ${widget.character.name} with:',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              for (final StudioCharacter other in others)
                ListTile(
                  leading: const Icon(Icons.person),
                  title: Text(other.name),
                  trailing: _other?.id == other.id
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () => setState(() => _other = other),
                ),
              if (result != null) ...[
                const Divider(),
                Text(
                  'Strong matches: ${result.strong.length} · '
                  'Possible: ${result.possible.length} · '
                  'Conflicts: ${result.conflicts.length}',
                ),
                _group('Strong matches (Fave/Yes in both)', result.strong),
                _group('Possible (Maybe)', result.possible),
                _group('Conflicts (Fave/Yes vs No)', result.conflicts),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _group(String title, List<String> names) {
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
          Text(names.isEmpty ? 'None' : names.join(', ')),
        ],
      ),
    );
  }
}
