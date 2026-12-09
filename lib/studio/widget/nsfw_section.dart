import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// The NSFW section (Creator / Fiction / Feeds): everything
/// manually marked NSFW in this mode, local only. Opening it
/// while NSFW is off goes through [passNsfwGate] first.
class NsfwSectionPage extends StatelessWidget {
  const NsfwSectionPage({super.key, required this.mode});

  /// Mode label: Creator, Fiction or Feeds.
  final String mode;

  @override
  Widget build(BuildContext context) {
    final ContentMarks marks = ContentMarks.instance;
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(title: Text('NSFW · $mode')),
      ),
      drawer: const RouterDrawer(),
      body: ValueListenableBuilder<int>(
        valueListenable: marks.version,
        builder: (context, _, _) {
          final List<String> elements = marks.markedElements();
          if (elements.isEmpty) {
            return const Center(
              child: IconMessage(
                icon: Icon(Icons.visibility_off_outlined),
                title: Text('Nothing marked NSFW yet'),
              ),
            );
          }
          return ListView(
            children: [
              for (final String key in elements)
                ListTile(
                  leading: const Icon(Icons.visibility_off_outlined),
                  title: Text(key),
                  subtitle: const Text('Marked NSFW locally'),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: 'Unmark',
                    onPressed: () => marks.setElementNsfw(key, false),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Opens the NSFW section for [mode], gated when NSFW is off.
Future<void> openNsfwSection(BuildContext context, String mode) async {
  if (!await passNsfwGate(context)) return;
  if (!context.mounted) return;
  await Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (context) => NsfwSectionPage(mode: mode)));
}
