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

/// Agreed auto-NSFW signals for imports: explicit ratings and
/// NSFW/adult tags. Editable by the user before importing.
bool nsfwSuggested({Iterable<String> tags = const [], String? rating}) {
  final String r = (rating ?? '').trim().toLowerCase();
  if (const {
    'adult',
    'mature',
    'explicit',
    'nsfw',
    '18+',
    'r18',
    'x',
  }.contains(r)) {
    return true;
  }
  for (final String tag in tags) {
    final String t = tag.trim().toLowerCase().replaceAll('-', '_');
    if (const {
      'nsfw',
      'adult',
      'explicit',
      'mature',
      'r18',
      '18+',
      'porn',
      'erotica',
    }.contains(t)) {
      return true;
    }
  }
  return false;
}

class NsfwImportCheckbox extends StatelessWidget {
  const NsfwImportCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      title: const Text('NSFW'),
      subtitle: const Text('Hide while NSFW is off.'),
      value: value,
      onChanged: (next) => onChanged(next ?? false),
    );
  }
}

/// Visible, editable NSFW choice before an import. Null = cancel.
Future<bool?> askNsfwImport(
  BuildContext context, {
  required bool suggested,
  String title = 'Import',
}) async {
  bool value = suggested;
  return showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: Text(title),
        content: NsfwImportCheckbox(
          value: value,
          onChanged: (next) => setDialogState(() => value = next),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(value),
            child: const Text('Import'),
          ),
        ],
      ),
    ),
  );
}
