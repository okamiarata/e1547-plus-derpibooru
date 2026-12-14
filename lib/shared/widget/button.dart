import 'package:flutter/material.dart';

class ActionButton extends StatelessWidget {
  const ActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.compact = false,
  });

  final Widget icon;
  final Widget label;
  final VoidCallback onTap;

  /// §350 post detail: icon above label in a narrower,
  /// shorter button so it fits beside the artist name.
  final bool compact;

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
              child: compact
                  ? IconTheme(data: const IconThemeData(size: 18), child: icon)
                  : icon,
            ),
            DefaultTextStyle(
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.fade,
              style: compact
                  ? (Theme.of(context).textTheme.bodySmall ??
                            const TextStyle(fontSize: 10))
                        .copyWith(fontSize: 10, height: 1.1)
                  : Theme.of(context).textTheme.bodyMedium ??
                        TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: Colors.grey[700],
                        ),
              child: label,
            ),
          ],
        ),
      ),
    );
  }
}
