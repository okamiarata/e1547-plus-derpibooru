import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Mark/unmark buttons for a tag or artist as NSFW or AI
/// content (local FluffyHoofs marks only — never written to
/// the source account). Shown in the tag info prompt and the
/// artist About/Info.
class ContentMarkButtons extends StatelessWidget {
  const ContentMarkButtons({
    super.key,
    required this.host,
    this.tag,
    this.artist,
    this.poolKey,
  });

  final String host;
  final String? tag;
  final String? artist;
  final String? poolKey;

  @override
  Widget build(BuildContext context) {
    final ContentMarks marks = ContentMarks.instance;
    return ValueListenableBuilder<int>(
      valueListenable: marks.version,
      builder: (context, _, _) {
        Widget button({required bool ai, required String label}) {
          final bool marked = poolKey != null
              ? marks.isPoolMarked(host: host, poolKey: poolKey!, ai: ai)
              : tag != null
              ? marks.isTagMarked(host: host, tag: tag!, ai: ai)
              : marks.isArtistMarked(host: host, artist: artist ?? '', ai: ai);
          return ActionButton(
            icon: Icon(marked ? Icons.check_circle : Icons.circle_outlined),
            label: Text(marked ? 'Marked $label' : 'Mark $label'),
            onTap: () {
              if (poolKey != null) {
                marks.togglePool(host: host, poolKey: poolKey!, ai: ai);
              } else if (tag != null) {
                marks.toggleTag(host: host, tag: tag!, ai: ai);
              } else if (artist != null) {
                marks.toggleArtist(host: host, artist: artist!, ai: ai);
              }
            },
          );
        }

        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            button(ai: false, label: 'NSFW'),
            button(ai: true, label: context.tr('AI')),
          ],
        );
      },
    );
  }
}
