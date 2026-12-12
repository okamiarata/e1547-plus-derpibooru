import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/widget/character_type_icon.dart';
import 'package:flutter/material.dart';

/// One option of a [CategorySegmentedButton].
typedef CategorySegment<T> = ({T value, String label, IconData? icon});

/// Primary category selector (§150): a segmented button with
/// icons, like the character Profile/Roleplay/NSFW columns,
/// used for the main category row of every section. Secondary
/// rows (tags, providers, works…) keep their chips. Scrolls
/// sideways when the categories do not fit.
class CategorySegmentedButton<T> extends StatelessWidget {
  const CategorySegmentedButton({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.scrollable = true,
  });

  final List<CategorySegment<T>> segments;
  final T selected;
  final ValueChanged<T> onChanged;

  /// False when already inside a sideways-scrolling row.
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final Widget button = SegmentedButton<T>(
      segments: [
        for (final CategorySegment<T> segment in segments)
          ButtonSegment<T>(
            value: segment.value,
            icon: segment.icon == null
                ? null
                : CharacterGlyphIcon(segment.icon!),
            label: Text(segment.label),
          ),
      ],
      selected: {selected},
      onSelectionChanged: (selection) => onChanged(selection.single),
    );
    return scrollable ? HorizontalWheelScrollView(child: button) : button;
  }
}
