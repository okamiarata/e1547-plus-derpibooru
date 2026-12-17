import 'package:flutter/material.dart';

class MouseCursorRegion extends StatelessWidget {
  const MouseCursorRegion({
    super.key,
    this.child,
    this.onTap,
    this.onLongPress,
    this.onSecondaryTap,
    this.behavior,
  });

  /// The child of this area.
  final Widget? child;

  /// Called when a tap with a primary button has occurred.
  final VoidCallback? onTap;

  /// Called when a long press gesture with a primary button has occured.
  final VoidCallback? onLongPress;

  /// Called when a tap with a secondary button has occurred.
  final VoidCallback? onSecondaryTap;

  /// How this gesture detector should behave during hit testing.
  final HitTestBehavior? behavior;

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: [onTap, onLongPress, onSecondaryTap].any((e) => e != null)
        ? SystemMouseCursors.click
        : MouseCursor.defer,
    hitTestBehavior: HitTestBehavior.deferToChild,
    child: GestureDetector(
      behavior: behavior,
      onTap: onTap,
      onLongPress: onLongPress,
      onSecondaryTap: onSecondaryTap,
      child: child,
    ),
  );
}

/// §629: desktop hover for clickable detail surfaces
/// (artist name, tags) — the same whitish tone other
/// surfaces show, over the whole tap zone. A bare
/// InkWell painted under the detail's opaque background
/// and showed nothing on desktop.
class HoverInkWell extends StatelessWidget {
  const HoverInkWell({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.onSecondaryTap,
    this.borderRadius = const BorderRadius.all(Radius.circular(4)),
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onSecondaryTap;
  final BorderRadius borderRadius;

  static Color hoverTone(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? Colors.white.withValues(alpha: 0.10)
      : Colors.black.withValues(alpha: 0.06);

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    child: InkWell(
      borderRadius: borderRadius,
      hoverColor: hoverTone(context),
      splashColor: hoverTone(context),
      onTap: onTap,
      onLongPress: onLongPress,
      onSecondaryTap: onSecondaryTap,
      child: child,
    ),
  );
}
