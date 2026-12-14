import 'package:flutter/material.dart';

/// §366 circular count badge: the number is ringed, never
/// bare text beside a label. Theme primary fill with
/// onPrimary text contrasts on both the selected and
/// unselected segment backgrounds; large counts become a
/// pill so digits never clip.
class CountBadge extends StatelessWidget {
  const CountBadge({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String text = count > 999 ? '999+' : '$count';
    return Container(
      constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.primary,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: scheme.surface, width: 1.2),
      ),
      alignment: Alignment.center,
      child: Text(
        text,
        style: TextStyle(
          color: scheme.onPrimary,
          fontSize: 12,
          fontWeight: FontWeight.bold,
          height: 1,
        ),
      ),
    );
  }
}

/// Segment label with its count in a [CountBadge]:
/// `Audio (badge)`, never `Audio 12` as plain text.
class SegmentCountLabel extends StatelessWidget {
  const SegmentCountLabel(this.label, this.count, {super.key});

  final String label;
  final int count;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      const SizedBox(width: 6),
      CountBadge(count: count),
    ],
  );
}
