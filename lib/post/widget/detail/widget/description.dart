import 'package:e1547/client/client.dart';
import 'package:e1547/markup/markup.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

class DescriptionDisplay extends StatelessWidget {
  const DescriptionDisplay({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    final String host = context.read<Client>().host;
    final bool readableText =
        post.ext == 'txt' &&
        (isFurAffinityHost(host) ||
            isDeviantArtHost(host) ||
            isSoFurryHost(host)) &&
        post.sources.isNotEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (readableText) ...[
          FilledButton.icon(
            onPressed: () => showFanficImportDialog(
              context,
              initialInput: post.sources.first,
            ),
            icon: const Icon(Icons.menu_book),
            label: const Text('Read'),
          ),
          const SizedBox(height: 8),
        ],
        HiddenWidget(
          show: post.description.trim().isNotEmpty,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: DTextFold(text: _deduped(post.description)),
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(),
            ],
          ),
        ),
      ],
    );
  }
}

/// Drops repeated title/paragraph blocks (text posts often
/// carry title + body twice in the description).
String _deduped(String text) {
  final Set<String> seen = {};
  final List<String> kept = [];
  for (final String block in text.split(RegExp(r'\n\s*\n'))) {
    final String trimmed = block.trim();
    if (trimmed.isEmpty) continue;
    if (seen.add(trimmed.toLowerCase())) kept.add(trimmed);
  }
  return kept.join('\n\n');
}
