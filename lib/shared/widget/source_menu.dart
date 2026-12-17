import 'package:e1547/shared/data/l10n.dart';
import 'package:flutter/material.dart';

/// The one shared source-menu presentation (Okami 2026-12-08):
/// Gallery Sources, Characters sources, Feed source and every
/// equivalent selector/administration/add menu use this header,
/// section and row design — no per-mode visual variants. The
/// header always carries a visible close (X); Android back and
/// Escape keep working through the sheet/dialog route itself.
class SourceMenuSheet extends StatelessWidget {
  const SourceMenuSheet({
    super.key,
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: context.tr('Close'),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ],
            ),
          ),
          ...children,
        ],
      ),
    );
  }
}

/// A section heading inside a [SourceMenuSheet].
class SourceMenuSection extends StatelessWidget {
  const SourceMenuSection(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(title, style: Theme.of(context).textTheme.titleMedium),
    );
  }
}

/// §619: the one chosen-source indicator everywhere —
/// the mini menu's accent check (Okami: the Manage
/// accounts dot was nearly invisible). Manage accounts,
/// Gallery/Multimedia/Feeds/Fiction/Creator selectors
/// and split/tab panels all show this, never a dot.
class SelectedSourceCheck extends StatelessWidget {
  const SelectedSourceCheck({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: context.tr('Selected source'),
      child: Icon(
        Icons.check,
        key: const Key('selected-source-check'),
        color: Theme.of(context).colorScheme.primary,
      ),
    );
  }
}

/// One source row: icon, name, user/host or description,
/// selection check and the section's own action
/// (Add/Edit/Sync/pin/…) as [trailing].
class SourceMenuTile extends StatelessWidget {
  const SourceMenuTile({
    super.key,
    required this.leading,
    required this.title,
    this.subtitle,
    this.subtitleWidget,
    this.trailing,
    this.selected = false,
    this.onTap,
    this.onLongPress,
  });

  final Widget leading;
  final String title;
  final String? subtitle;
  final Widget? subtitleWidget;
  final Widget? trailing;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: leading,
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle:
          subtitleWidget ??
          (subtitle == null
              ? null
              : Text(subtitle!, maxLines: 2, overflow: TextOverflow.ellipsis)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [if (selected) const SelectedSourceCheck(), ?trailing],
      ),
      selected: selected,
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}

/// Shared empty state shown only when no source is selected
/// (Okami 2026-12-08), same design as Manage feeds empty.
class SourceEmptyState extends StatelessWidget {
  const SourceEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    required this.buttonLabel,
    required this.onPressed,
  });

  final IconData icon;
  final String title;
  final String message;
  final String buttonLabel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48),
            const SizedBox(height: 16),
            Text(
              title,
              style: const TextStyle(fontSize: 20),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onPressed,
              icon: const Icon(Icons.add),
              label: Text(buttonLabel),
            ),
          ],
        ),
      ),
    );
  }
}
