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
    this.counts,
  });

  final List<CategorySegment<T>> segments;
  final T selected;
  final ValueChanged<T> onChanged;

  /// False when already inside a sideways-scrolling row.
  final bool scrollable;

  /// §366 optional per-segment counts, aligned with
  /// [segments]; shown as circular badges, never bare text.
  final List<int?>? counts;

  @override
  Widget build(BuildContext context) {
    // §425 mobile: category row spans the full width
    // under the search bar; many categories scroll
    // horizontally at a readable segment width.
    return LayoutBuilder(
      builder: (context, constraints) {
        final bool mobile = constraints.maxWidth < 600;
        final double width = mobile
            ? (segments.length * 96.0).clamp(
                constraints.maxWidth,
                double.infinity,
              )
            : 0;
        final Widget button = SegmentedButton<T>(
          // §449: no selected checkmark shifting the
          // icon + label group off center; the accent
          // fill already marks the selection.
          showSelectedIcon: false,
          expandedInsets: mobile ? EdgeInsets.zero : null,
          segments: [
            for (final (int index, CategorySegment<T> segment)
                in segments.indexed)
              ButtonSegment<T>(
                value: segment.value,
                icon: segment.icon == null
                    ? null
                    : CharacterGlyphIcon(segment.icon!),
                label: counts?[index] == null
                    ? Text(segment.label)
                    : SegmentCountLabel(segment.label, counts![index]!),
              ),
          ],
          selected: {selected},
          onSelectionChanged: (selection) => onChanged(selection.single),
        );
        final Widget sized = mobile
            ? SizedBox(width: width, child: button)
            : button;
        return scrollable ? HorizontalWheelScrollView(child: sized) : sized;
      },
    );
  }
}
