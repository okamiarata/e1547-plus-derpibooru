import 'package:e1547/shared/widget/ontap.dart';
import 'package:flutter/material.dart';

/// §1205: foreground that stays readable on an accent
/// fill — dark text on light accents (the default gold),
/// light text on dark ones. A selected button filled with
/// primaryContainer but keeping the default primary
/// foreground painted gold text on gold (Pixiv/FANBOX/
/// BOOTH selector, Okami PC 2026-12-30): the selected
/// label was invisible.
Color onAccentColor(Color accent) =>
    ThemeData.estimateBrightnessForColor(accent) == Brightness.light
    ? Colors.black
    : Colors.white;

class ActionButton extends StatelessWidget {
  const ActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.compact = false,
    this.color,
  });

  final Widget icon;
  final Widget label;
  final VoidCallback onTap;

  /// §350 post detail: icon above label in a narrower,
  /// shorter button so it fits beside the artist name.
  final bool compact;

  /// §422 Subscribe state colour: white (onSurface in
  /// dark themes) when not subscribed, accent/yellow
  /// when subscribed. §519: null means the theme
  /// foreground, never black icons on a dark sheet.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    // §519: an IconThemeData with a null colour wiped the
    // inherited theme and Icons fell back to black, so
    // pool/Tailspace sheet buttons (share/export/
    // Subscribe/Mark) showed black glyphs over white
    // labels. §448 had only whitened the tag sheet by
    // hand. Default every ActionButton to onSurface —
    // white on the dark sheets Okami uses, readable on
    // light palettes — so all sheets sweep together.
    final Color foreground = color ?? Theme.of(context).colorScheme.onSurface;
    return MaterialButton(
      // §629: whitish desktop hover (Subscribe included);
      // foreground stays white unsubscribed / accent
      // yellow subscribed.
      hoverColor: HoverInkWell.hoverTone(context),
      textColor: foreground,
      onPressed: onTap,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      minWidth: compact ? 54 : 60,
      height: compact ? 44 : 60,
      padding: compact
          ? const EdgeInsets.symmetric(horizontal: 2, vertical: 2)
          : null,
      materialTapTargetSize: compact ? MaterialTapTargetSize.shrinkWrap : null,
      child: SizedBox(
        width: compact ? 50 : null,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 2 : 8,
                vertical: compact ? 0 : 2,
              ),
              child: IconTheme(
                data: IconThemeData(
                  size: compact ? 18 : null,
                  color: foreground,
                ),
                child: icon,
              ),
            ),
            DefaultTextStyle(
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.fade,
              style: compact
                  ? (Theme.of(context).textTheme.bodySmall ??
                            const TextStyle(fontSize: 10))
                        .copyWith(fontSize: 10, height: 1.1, color: foreground)
                  : (Theme.of(context).textTheme.bodyMedium ??
                            TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: Colors.grey[700],
                            ))
                        .copyWith(color: foreground),
              child: label,
            ),
          ],
        ),
      ),
    );
  }
}

/// §425: a dropdown button whose WHOLE zone opens it —
/// icon, text and chevron alike — with a large hit area
/// and a faint circular ripple like the ⋮ button, never
/// a small rectangle over just the icon/arrow.
class DropdownZoneButton extends StatelessWidget {
  const DropdownZoneButton({
    super.key,
    required this.onTap,
    required this.child,
    this.tooltip,
    this.minWidth = 76,
    this.minHeight = 56,
  });

  final VoidCallback? onTap;
  final Widget child;
  final String? tooltip;
  final double minWidth;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final Widget button = InkResponse(
      highlightShape: BoxShape.circle,
      radius: 28,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: minWidth, minHeight: minHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Center(heightFactor: 1, child: child),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

/// §449: a top-row choice chip whose icon + label group is
/// truly centered with symmetric padding. The stock
/// ChoiceChip avatar slot (24px around a 16-18px glyph)
/// plus asymmetric labelPadding pushed the content off
/// center with irregular insets (Okami, 2026-12-15), so
/// the icon rides inside the label row instead, the
/// checkmark never shifts the group, and both sides get
/// the same 12px.
class CenteredChoiceChip extends StatelessWidget {
  const CenteredChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
    this.icon,
    this.iconSize = 18,
    this.labelStyle,
    this.expand = false,
  });

  final String label;
  final bool selected;
  final ValueChanged<bool>? onSelected;
  final IconData? icon;
  final double iconSize;
  final TextStyle? labelStyle;

  /// §466: fill the width given (full-width top rows);
  /// icon + label stay centered.
  final bool expand;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      showCheckmark: false,
      labelPadding: EdgeInsets.zero,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      label: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[
            Icon(icon, size: iconSize),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: labelStyle,
            ),
          ),
        ],
      ),
      selected: selected,
      onSelected: onSelected,
    );
  }
}
