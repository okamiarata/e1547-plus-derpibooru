import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// NSFW gate (§395): while NSFW is off, NSFW-marked
/// content and NSFW sections/sources (Pixiv R-18 and
/// friends) are simply hidden — no notice, no Activate
/// dialog. Callers just do not open anything. Turning
/// NSFW back on in Settings/the switcher restores them.
Future<bool> passNsfwGate(BuildContext context) async =>
    !nsfwHiddenSwitch.value;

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
      subtitle: Text(context.tr('Hide while NSFW is off.')),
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
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(value),
            child: Text(context.tr('Import')),
          ),
        ],
      ),
    ),
  );
}
