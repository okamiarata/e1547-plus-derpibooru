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

/// The three-mode selector shown above a comic/pool.
class ComicViewModeSelector extends StatelessWidget {
  const ComicViewModeSelector({
    super.key,
    required this.mode,
    required this.onChanged,
  });
  final ComicViewMode mode;
  final ValueChanged<ComicViewMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<ComicViewMode>(
      segments: [
        for (final ComicViewMode value in ComicViewMode.values)
          ButtonSegment<ComicViewMode>(
            value: value,
            icon: Icon(value.icon),
            label: Text(value.label),
          ),
      ],
      selected: {mode},
      onSelectionChanged: (selection) => onChanged(selection.first),
    );
  }
}
