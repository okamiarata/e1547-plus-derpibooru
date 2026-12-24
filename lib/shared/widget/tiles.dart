import 'dart:math';

import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

enum GridQuilt { square, vertical }

/// §672: Gallery grid density. At least two columns on a
/// phone-width content area whatever tile size is stored,
/// so the grid never collapses to one half-width column
/// with a black right side (Pixiv, Okami 2026-12-17).
int tileCrossAxisCount(double maxWidth, int tileSize) =>
    max(maxWidth >= 300 ? 2 : 1, maxWidth / tileSize).round();

/// §961: exact columns picked for this panel's mode
/// (0 = Auto). Split panels read their own mode.
int chosenGridColumns(BuildContext context, Settings settings) =>
    settings.gridColumnsFor(
      DrawerModeScope.maybeOf(context)?.mode ?? settings.drawerMode.value,
    );

class TileLayoutData extends InheritedWidget {
  const TileLayoutData({
    super.key,
    required super.child,
    required this.tileHeightFactor,
    required this.tileSize,
    required this.mainAxisCount,
    required this.crossAxisCount,
    required this.stagger,
    this.gridColumns = 0,
  });

  final double tileHeightFactor;
  final int tileSize;
  final int mainAxisCount;
  final int crossAxisCount;
  final GridQuilt stagger;

  /// §961: exact chosen columns, 0 = Auto.
  final int gridColumns;

  @override
  bool updateShouldNotify(covariant TileLayoutData oldWidget) =>
      (oldWidget.tileHeightFactor != tileHeightFactor ||
      oldWidget.tileSize != tileSize ||
      oldWidget.mainAxisCount != mainAxisCount ||
      oldWidget.crossAxisCount != crossAxisCount ||
      oldWidget.stagger != stagger ||
      oldWidget.gridColumns != gridColumns);
}

class TileLayout extends StatelessWidget {
  const TileLayout({
    super.key,
    required this.child,
    this.tileHeightFactor = 1.2,
    this.tileSize,
    this.stagger,
  });

  final Widget child;
  final double tileHeightFactor;
  final int? tileSize;
  final GridQuilt? stagger;

  static TileLayoutData of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TileLayoutData>()!;

  static TileLayoutData? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TileLayoutData>();

  @override
  Widget build(BuildContext context) {
    final Settings settings = context.watch<Settings>();
    return ValueListenableBuilder<int>(
      valueListenable: settings.tileSize,
      builder: (context, tileSize, child) => ValueListenableBuilder<GridQuilt>(
        valueListenable: settings.quilt,
        builder: (context, stagger, child) =>
            ValueListenableBuilder<List<String>>(
              valueListenable: settings.gridColumnsByMode,
              builder: (context, _, child) =>
                  ValueListenableBuilder<DrawerMode>(
                    valueListenable: settings.drawerMode,
                    builder: (context, _, child) => LayoutBuilder(
                      builder: (context, constraints) {
                        tileSize = this.tileSize ?? tileSize;
                        stagger = this.stagger ?? stagger;
                        final int gridColumns = chosenGridColumns(
                          context,
                          settings,
                        );
                        int crossAxisCount = gridColumns > 0
                            ? gridColumns
                            : tileCrossAxisCount(
                                constraints.maxWidth,
                                tileSize,
                              );
                        int mainAxisCount = max(
                          1,
                          constraints.maxHeight / tileSize,
                        ).round();
                        return TileLayoutData(
                          tileHeightFactor: tileHeightFactor,
                          tileSize: tileSize,
                          mainAxisCount: mainAxisCount,
                          crossAxisCount: crossAxisCount,
                          stagger: stagger,
                          gridColumns: gridColumns,
                          child: this.child,
                        );
                      },
                    ),
                  ),
            ),
      ),
    );
  }
}

/// §376: shared customization for every tile grid in the
/// app. Tile size + Quilt from Settings drive the delegate
/// (default 200 -> 220 extent, matching the old hardcoded
/// grids); square quilt uses the standard tile height
/// factor, vertical quilt keeps the section's tall aspect.
/// Reads TileLayout when present (rebuilds on change via
/// its notify), otherwise watches Settings directly, and
/// falls back to defaults without either ancestor.
SliverGridDelegate customGridDelegate(
  BuildContext context, {
  double aspectRatio = 0.72,
  double spacing = 12,
  double? mainAxisExtent,
}) {
  final TileLayoutData? layout = TileLayout.maybeOf(context);
  final _TileCustomization? scope = context
      .dependOnInheritedWidgetOfExactType<_TileCustomization>();
  int tileSize = layout?.tileSize ?? scope?.tileSize ?? 200;
  GridQuilt quilt = layout?.stagger ?? scope?.quilt ?? GridQuilt.square;
  int gridColumns = layout?.gridColumns ?? scope?.gridColumns ?? 0;
  try {
    final Settings settings = context.watch<Settings>();
    if (layout == null && scope == null) {
      tileSize = settings.tileSize.value;
      quilt = settings.quilt.value;
    }
    // §961: a split panel's own mode wins over the
    // app-wide scope (which only knows the primary).
    gridColumns = chosenGridColumns(context, settings);
  } on Object {
    // No Settings ancestor (isolated tests/previews).
  }
  final double aspectRatioValue = quilt == GridQuilt.vertical
      ? aspectRatio
      : 1 / 1.2;
  if (gridColumns > 0) {
    return SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: gridColumns,
      childAspectRatio: aspectRatioValue,
      mainAxisExtent: mainAxisExtent == null
          ? null
          : mainAxisExtent * tileSize / 200,
      crossAxisSpacing: spacing,
      mainAxisSpacing: spacing,
    );
  }
  return SliverGridDelegateWithMaxCrossAxisExtent(
    maxCrossAxisExtent: tileSize * 1.1,
    childAspectRatio: aspectRatioValue,
    mainAxisExtent: mainAxisExtent == null
        ? null
        : mainAxisExtent * tileSize / 200,
    crossAxisSpacing: spacing,
    mainAxisSpacing: spacing,
  );
}

class _TileCustomization extends InheritedWidget {
  const _TileCustomization({
    required this.tileSize,
    required this.quilt,
    required this.gridColumns,
    required super.child,
  });

  final int tileSize;
  final GridQuilt quilt;
  final int gridColumns;

  @override
  bool updateShouldNotify(covariant _TileCustomization oldWidget) =>
      oldWidget.tileSize != tileSize ||
      oldWidget.quilt != quilt ||
      oldWidget.gridColumns != gridColumns;
}

/// §376: app-wide Tile size/Quilt scope so grids without a
/// TileLayout ancestor still rebuild when Settings change.
class TileCustomizationScope extends StatelessWidget {
  const TileCustomizationScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final Settings settings = context.watch<Settings>();
    return ValueListenableBuilder<int>(
      valueListenable: settings.tileSize,
      builder: (context, tileSize, child) => ValueListenableBuilder<GridQuilt>(
        valueListenable: settings.quilt,
        builder: (context, quilt, child) =>
            ValueListenableBuilder<List<String>>(
              valueListenable: settings.gridColumnsByMode,
              builder: (context, _, child) =>
                  ValueListenableBuilder<DrawerMode>(
                    valueListenable: settings.drawerMode,
                    builder: (context, _, child) => _TileCustomization(
                      tileSize: tileSize,
                      quilt: quilt,
                      gridColumns: chosenGridColumns(context, settings),
                      child: child!,
                    ),
                    child: child,
                  ),
              child: child,
            ),
        child: child,
      ),
      child: child,
    );
  }
}

/// §639: Gallery view toggle at the top — normal grid
/// (square quilt) or Pinterest masonry tiles at the post's
/// full aspect ratio (vertical quilt), column width from
/// the responsive tile layout. Persists in Settings (the
/// same Quilt setting), so it survives restarts and every
/// Gallery/pool grid follows it.
class GalleryQuiltToggleButton extends StatelessWidget {
  const GalleryQuiltToggleButton({super.key});

  @override
  Widget build(BuildContext context) {
    final Settings settings = context.watch<Settings>();
    return ValueListenableBuilder<GridQuilt>(
      valueListenable: settings.quilt,
      builder: (context, quilt, _) {
        final bool masonry = quilt == GridQuilt.vertical;
        return IconButton(
          icon: Icon(masonry ? Icons.grid_view : Icons.dashboard),
          tooltip: masonry
              ? context.tr('Normal grid')
              : context.tr('Pinterest tiles'),
          onPressed: () => settings.quilt.value = masonry
              ? GridQuilt.square
              : GridQuilt.vertical,
        );
      },
    );
  }
}
