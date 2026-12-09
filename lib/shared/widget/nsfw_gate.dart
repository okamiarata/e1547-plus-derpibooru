import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// NSFW gate (Okami 2026-12-08): opening NSFW-marked content
/// or an NSFW section while NSFW is off asks first. Activate
/// turns the global local switch on and proceeds; Cancel
/// opens nothing and changes nothing. Returns true when the
/// caller may proceed.
Future<bool> passNsfwGate(BuildContext context) async {
  if (!nsfwHiddenSwitch.value) return true;
  final bool? activate = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('NSFW content'),
      content: const Text(
        'This content is marked NSFW. You need to activate '
        'NSFW content to view it.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Activate NSFW'),
        ),
      ],
    ),
  );
  if (activate != true) return false;
  enableNsfwContent?.call();
  return true;
}

/// Mark/unmark NSFW button for any creatable element
/// (`kind:id` key), local only.
class ElementNsfwMarkButton extends StatelessWidget {
  const ElementNsfwMarkButton({super.key, required this.elementKey});

  final String elementKey;

  @override
  Widget build(BuildContext context) {
    final ContentMarks marks = ContentMarks.instance;
    return ValueListenableBuilder<int>(
      valueListenable: marks.version,
      builder: (context, _, _) {
        final bool marked = marks.isElementNsfw(elementKey);
        return ActionButton(
          icon: Icon(marked ? Icons.check_circle : Icons.circle_outlined),
          label: Text(marked ? 'Marked NSFW' : 'Mark NSFW'),
          onTap: () => marks.toggleElementNsfw(elementKey),
        );
      },
    );
  }
}
