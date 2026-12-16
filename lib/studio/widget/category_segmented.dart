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
        // §573: segment width from the real label, never a
        // fixed 96 that wrapped/cut long categories
        // ("In progress", "Delivered") on the phone. The
        // row scrolls sideways when the total overflows.
        final TextStyle labelStyle =
            Theme.of(context).textTheme.labelLarge ?? const TextStyle();
        double segmentWidth(CategorySegment<T> segment, int index) {
          final TextPainter painter = TextPainter(
            text: TextSpan(text: segment.label, style: labelStyle),
            maxLines: 1,
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
          )..layout();
          final double icon = segment.icon == null ? 0 : 32;
          final double count = counts?[index] == null ? 0 : 28;
          return (painter.width + icon + count + 28).clamp(88, 220);
        }

        final List<double> widths = [
          for (final (int i, CategorySegment<T> segment) in segments.indexed)
            segmentWidth(segment, i),
        ];
        final double total = widths.fold(0.0, (a, b) => a + b);
        // §582: SegmentedButton split the row into equal
        // shares, so a long label ("Community" in Feeds)
        // was cut while short ones ("All") had spare room,
        // whatever total width §573 computed. Each segment
        // now gets its real label width (extra room shared
        // evenly so the row still spans the full width),
        // and the row scrolls sideways on overflow.
        final double extra =
            constraints.maxWidth.isFinite && total < constraints.maxWidth
            ? (constraints.maxWidth - total) / segments.length
            : 0;
        final ColorScheme colors = Theme.of(context).colorScheme;
        final Widget button = Container(
          height: 40,
          decoration: BoxDecoration(
            border: Border.all(color: colors.outline),
            borderRadius: BorderRadius.circular(20),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (int index, CategorySegment<T> segment)
                    in segments.indexed) ...[
                  if (index > 0) Container(width: 1, color: colors.outline),
                  SizedBox(
                    width: widths[index] + extra,
                    child: Material(
                      color: segment.value == selected
                          ? colors.secondaryContainer
                          : colors.surface,
                      child: InkWell(
                        onTap: () => onChanged(segment.value),
                        child: Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (segment.icon != null) ...[
                                CharacterGlyphIcon(segment.icon!),
                                const SizedBox(width: 8),
                              ],
                              Flexible(
                                child: counts?[index] == null
                                    ? Text(
                                        segment.label,
                                        maxLines: 1,
                                        softWrap: false,
                                        style: labelStyle.copyWith(
                                          color: segment.value == selected
                                              ? colors.onSecondaryContainer
                                              : colors.onSurface,
                                        ),
                                      )
                                    : SegmentCountLabel(
                                        segment.label,
                                        counts![index]!,
                                      ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
        return scrollable ? HorizontalWheelScrollView(child: button) : button;
      },
    );
  }
}
