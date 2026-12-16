import 'package:e1547/shared/data/l10n.dart';
import 'package:flutter/material.dart';
import 'package:notified_preferences/notified_preferences.dart';

/// How one comic/pool is viewed (Okami, 2026-12-12): the
/// grid, continuous downward reading (all pages in order),
/// and sideways page-by-page reading. One selector and one
/// local preference shared by Creator Comics, Fiction Comics
/// and the original Gallery pools.
enum ComicViewMode { grid, vertical, lateral }

extension ComicViewModeLabel on ComicViewMode {
  String get label => switch (this) {
    ComicViewMode.grid => 'Grid',
    ComicViewMode.vertical => 'Read down',
    ComicViewMode.lateral => 'Sideways',
  };
  IconData get icon => switch (this) {
    ComicViewMode.grid => Icons.grid_view,
    ComicViewMode.vertical => Icons.view_day_outlined,
    ComicViewMode.lateral => Icons.view_carousel_outlined,
  };
}

const String comicViewModePreferenceKey = 'comicViewMode.v1';

ComicViewMode comicViewModeFromName(String? name) => ComicViewMode.values
    .firstWhere((mode) => mode.name == name, orElse: () => ComicViewMode.grid);

Future<ComicViewMode> loadComicViewMode() async {
  try {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return comicViewModeFromName(prefs.getString(comicViewModePreferenceKey));
  } on Object {
    return ComicViewMode.grid;
  }
}

Future<void> saveComicViewMode(ComicViewMode mode) async {
  try {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(comicViewModePreferenceKey, mode.name);
  } on Object {
    // Preference is best-effort; the mode still applies.
  }
}

/// The three reading modes as a dropdown on the book
/// (reading) button in the top bar (Okami, 2026-12-12: not a
/// segmented bar under the title). The active mode is checked.
class ComicViewModeMenuButton extends StatelessWidget {
  const ComicViewModeMenuButton({
    super.key,
    required this.mode,
    required this.onChanged,
    this.enabled = true,
  });
  final ComicViewMode mode;
  final ValueChanged<ComicViewMode> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<ComicViewMode>(
      tooltip: context.tr('Reading mode'),
      icon: const Icon(Icons.auto_stories),
      enabled: enabled,
      initialValue: mode,
      onSelected: onChanged,
      itemBuilder: (context) => [
        for (final ComicViewMode value in ComicViewMode.values)
          CheckedPopupMenuItem<ComicViewMode>(
            value: value,
            checked: value == mode,
            child: Row(
              children: [
                Icon(value.icon),
                const SizedBox(width: 12),
                Text(value.label),
              ],
            ),
          ),
      ],
    );
  }
}

/// One sideways-reading page (Okami, 2026-12-12): a very
/// long page must not lose its top. Each page owns its
/// vertical scroll (never the shared primary controller,
/// whose offset leaked from the previous page and cropped
/// the top), starts at the top, centers short pages, and
/// scrolls vertically inside the page without losing the
/// lateral swipe between pages. [pageKey] identifies the
/// page so a new page never inherits the old offset.
class LateralComicPage extends StatelessWidget {
  const LateralComicPage({
    super.key,
    required this.pageKey,
    required this.child,
  });

  final Object pageKey;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      key: ValueKey(pageKey),
      primary: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: constraints.maxHeight),
        child: Center(child: child),
      ),
    ),
  );
}

/// The sideways page counter, translucent so it never hides
/// the page under it.
class LateralPageCounter extends StatelessWidget {
  const LateralPageCounter({
    super.key,
    required this.index,
    required this.count,
  });

  final int index;
  final int count;

  @override
  Widget build(BuildContext context) => Chip(
    visualDensity: VisualDensity.compact,
    backgroundColor: Theme.of(
      context,
    ).colorScheme.surface.withValues(alpha: 0.75),
    label: Text('${index + 1} / $count'),
  );
}
