import 'package:flutter/material.dart';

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

  /// §422 Subscribe state colour: white when not
  /// subscribed, accent/yellow when subscribed.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return MaterialButton(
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
                data: IconThemeData(size: compact ? 18 : null, color: color),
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
                        .copyWith(fontSize: 10, height: 1.1, color: color)
                  : (Theme.of(context).textTheme.bodyMedium ??
                            TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: Colors.grey[700],
                            ))
                        .copyWith(color: color),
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
