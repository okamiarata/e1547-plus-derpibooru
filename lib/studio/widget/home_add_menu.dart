import 'package:e1547/shared/data/l10n.dart';
import 'package:flutter/material.dart';

/// §413: one Home "+" menu design for Fiction, Creator and
/// Multimedia — same dialog, same dense rows with icon,
/// title and subtitle, same sizing. Choosing an entry opens
/// that section with its own add/create menu already open
/// (the callers wire `autoAdd`), never just navigation.
class HomeAddEntry {
  const HomeAddEntry({
    required this.value,
    required this.title,
    required this.subtitle,
    this.icon,
    this.leading,
    this.dividerBefore = false,
  });

  final String value;
  final String title;
  final String subtitle;
  final IconData? icon;
  final Widget? leading;
  final bool dividerBefore;
}

Future<String?> showHomeAddMenu(
  BuildContext context, {
  required String title,
  required List<HomeAddEntry> entries,
}) {
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      contentPadding: const EdgeInsets.symmetric(vertical: 8),
      content: SizedBox(
        width: 420,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.85,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final HomeAddEntry entry in entries) ...[
                if (entry.dividerBefore) const Divider(),
                ListTile(
                  dense: true,
                  leading: entry.leading ?? Icon(entry.icon ?? Icons.add),
                  title: Text(entry.title),
                  subtitle: Text(entry.subtitle),
                  onTap: () => Navigator.of(context).pop(entry.value),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

/// The Home "+" button itself, identical on every mode Home.
class HomeAddFab extends StatelessWidget {
  const HomeAddFab({super.key, required this.tooltip, required this.onPressed});

  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return FloatingActionButton(
      heroTag: 'home-add-fab',
      onPressed: onPressed,
      tooltip: tooltip,
      child: const Icon(Icons.add),
    );
  }
}

/// §416: one Home quantity card, the Creator "At a glance"
/// design shared by every mode Home (Creator, Fiction,
/// Multimedia): accent icon on top, count, label below.
/// Always selectable — tapping opens its section.
class HomeCountCard extends StatelessWidget {
  const HomeCountCard({
    super.key,
    required this.icon,
    required this.label,
    this.count,
    this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final int? count;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // Compact (§411) so several fit one phone-width row: no
    // Card margin, tight padding, label wrapping to at most
    // two lines with ellipsis instead of forcing width.
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          // Top-aligned so icon/count/label line up across a
          // row even when one card carries a subtitle.
          child: Column(
            children: [
              Icon(
                icon,
                size: 20,
                color: Theme.of(context).colorScheme.primary,
              ),
              if (count != null) const SizedBox(height: 4),
              if (count != null)
                Text(
                  count.toString(),
                  style: Theme.of(context).textTheme.titleLarge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
              // §447: long one-word labels (Subscriptions)
              // scale down to fit the tile instead of
              // clipping/ellipsizing against its border.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.bodySmall,
                  maxLines: 1,
                  softWrap: false,
                  textAlign: TextAlign.center,
                ),
              ),
              if (subtitle != null)
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    subtitle!,
                    style: Theme.of(context).textTheme.bodySmall,
                    maxLines: 1,
                    softWrap: false,
                    textAlign: TextAlign.center,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// §416: [HomeCountCard]s in rows of [mobileColumns] on a
/// phone (Fiction's 8 buttons = 2 rows of 4), one single row
/// on wider screens. Rows share width equally; an incomplete
/// last row keeps the same card width as the rows above.
class HomeCountGrid extends StatelessWidget {
  const HomeCountGrid({super.key, required this.cards, this.mobileColumns = 4});

  final List<HomeCountCard> cards;
  final int mobileColumns;

  @override
  Widget build(BuildContext context) {
    if (cards.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final int columns = constraints.maxWidth < 600
            ? mobileColumns.clamp(1, cards.length)
            : cards.length;
        final List<Widget> rows = [];
        for (int start = 0; start < cards.length; start += columns) {
          final List<HomeCountCard> row = cards.sublist(
            start,
            (start + columns).clamp(0, cards.length),
          );
          if (rows.isNotEmpty) rows.add(const SizedBox(height: 6));
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (int i = 0; i < columns; i++) ...[
                    if (i > 0) const SizedBox(width: 6),
                    Expanded(
                      child: i < row.length ? row[i] : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ),
          );
        }
        return Column(children: rows);
      },
    );
  }
}

/// §415: Home section title with its icon beside it, the
/// Multimedia Home style, shared by Fiction/Creator/
/// Multimedia Homes: accent icon, title, optional See all.
class HomeSectionHeader extends StatelessWidget {
  const HomeSectionHeader({
    super.key,
    required this.icon,
    required this.title,
    this.onSeeAll,
  });

  final IconData icon;
  final String title;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        if (onSeeAll != null)
          TextButton(onPressed: onSeeAll, child: Text(context.tr('See all'))),
      ],
    );
  }
}
