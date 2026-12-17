import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// §613: sideways paging on desktop. Flutter's default
/// [ScrollBehavior.dragDevices] excludes the mouse, so a
/// PageView could not be dragged sideways with it (Okami,
/// blep.art post 1/3). This scope opts mouse/trackpad into
/// dragging for the sideways reader only, and adds
/// Left/Right arrows once the reader has
/// focus (clicking it focuses it; text fields keep their
/// own focus and arrows). Scroll is NOT paging: the wheel
/// keeps zoom/pan on a large image and vertical reading.
/// Clicks still click (play) and the zoom recognizer
/// still wins when zoomed in.
class SidewaysPageScope extends StatefulWidget {
  const SidewaysPageScope({
    super.key,
    this.controller,
    this.showArrows = true,
    this.zoomController,
    this.counterCount,
    required this.child,
  });

  final PageController? controller;

  /// Visible desktop arrows; off where [GalleryButtons]
  /// already paints them around the scope.
  final bool showArrows;

  /// Zoom buttons in the same bottom-right row.
  final ZoomController? zoomController;

  /// Page counter (`1 / 3`) at the end of the row.
  final int? counterCount;
  final Widget child;

  @override
  State<SidewaysPageScope> createState() => _SidewaysPageScopeState();
}

class _SidewaysPageScopeState extends State<SidewaysPageScope> {
  final FocusNode _focus = FocusNode(debugLabel: 'sideways-pages');

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _turn(int delta) {
    final PageController? controller = widget.controller;
    if (controller == null || !controller.hasClients) return;
    final double? page = controller.page;
    if (page == null) return;
    controller.animateToPage(
      page.round() + delta,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeInOut,
    );
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    // Never steal arrows from a text field inside the page.
    final FocusNode? primary = FocusManager.instance.primaryFocus;
    if (primary != null && primary != _focus && primary.context != null) {
      bool editable = false;
      primary.context!.visitAncestorElements((element) {
        if (element.widget is EditableText) editable = true;
        return !editable;
      });
      if (editable) return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      _turn(-1);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      _turn(1);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final ScrollBehavior behavior = ScrollConfiguration.of(context);
    return Focus(
      focusNode: _focus,
      onKeyEvent: _onKey,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) {
          if (!_focus.hasFocus) _focus.requestFocus();
        },
        child: ScrollConfiguration(
          behavior: behavior.copyWith(
            dragDevices: {
              ...behavior.dragDevices,
              PointerDeviceKind.mouse,
              PointerDeviceKind.trackpad,
            },
          ),
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              widget.child,
              // Top layer: registers first for a horizontal
              // mouse wheel and swallows it, so wheel never
              // pages sideways (zoom/pan + vertical reading
              // keep scroll). Translucent: clicks/drag pass.
              Positioned.fill(
                child: Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerSignal: (event) {
                    if (event is PointerScrollEvent &&
                        event.kind == PointerDeviceKind.mouse &&
                        event.scrollDelta.dx.abs() >
                            event.scrollDelta.dy.abs()) {
                      GestureBinding.instance.pointerSignalResolver.register(
                        event,
                        (_) {},
                      );
                    }
                  },
                ),
              ),
              if (widget.showArrows && widget.controller != null)
                SidewaysControlsRow(
                  controller: widget.controller!,
                  zoomController: widget.zoomController,
                  counterCount: widget.counterCount,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// §613 exact spot (Okami): arrows and zoom in one row
/// at the bottom right, beside the page counter, above
/// the playback bar, never over the menu. Desktop /
/// large tablet widths only.
class SidewaysControlsRow extends StatelessWidget {
  const SidewaysControlsRow({
    super.key,
    required this.controller,
    this.zoomController,
    this.counterCount,
  });

  final PageController controller;
  final ZoomController? zoomController;
  final int? counterCount;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 700) return const SizedBox.shrink();
        return PlaybackBottomInsetBuilder(
          builder: (context, inset) => Align(
            alignment: Alignment.bottomRight,
            child: Padding(
              padding: EdgeInsets.only(right: 12, bottom: inset + 12),
              child: Material(
                type: MaterialType.transparency,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (zoomController != null)
                      ZoomButtons(controller: zoomController!),
                    GalleryPageButton(
                      controller: controller,
                      direction: HorizontalDirection.left,
                    ),
                    GalleryPageButton(
                      controller: controller,
                      direction: HorizontalDirection.right,
                    ),
                    if (counterCount != null)
                      AnimatedBuilder(
                        animation: controller,
                        builder: (context, _) {
                          final int page =
                              (controller.hasClients
                                      ? controller.page?.round() ?? 0
                                      : 0)
                                  .clamp(0, counterCount! - 1);
                          return Chip(
                            visualDensity: VisualDensity.compact,
                            backgroundColor: Theme.of(
                              context,
                            ).colorScheme.surface.withValues(alpha: 0.75),
                            label: Text('${page + 1} / $counterCount'),
                          );
                        },
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class GalleryButtons extends StatelessWidget {
  const GalleryButtons({
    super.key,
    required this.child,
    required this.controller,
  });

  final PageController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (![
      Platform.isWindows,
      Platform.isMacOS,
      Platform.isLinux,
    ].any((e) => e)) {
      return child;
    }
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          child,
          SidewaysControlsRow(controller: controller),
        ],
      ),
    );
  }
}

class GalleryPageButton extends StatefulWidget {
  const GalleryPageButton({
    super.key,
    required this.direction,
    required this.controller,
  });

  final HorizontalDirection direction;
  final PageController controller;

  @override
  State<GalleryPageButton> createState() => _GalleryPageButtonState();
}

class _GalleryPageButtonState extends State<GalleryPageButton> {
  bool dimButton = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.controller.hasClients &&
          widget.controller.position.hasContentDimensions) {
        setState(() {});
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    Widget getIcon() {
      switch (widget.direction) {
        case HorizontalDirection.left:
          return const Icon(
            Icons.keyboard_arrow_left,
            shadows: [Shadow(blurRadius: 9)],
          );
        case HorizontalDirection.right:
          return const Icon(
            Icons.keyboard_arrow_right,
            shadows: [Shadow(blurRadius: 9)],
          );
      }
    }

    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, child) {
        bool enabled = false;

        if (widget.controller.hasClients &&
            widget.controller.position.hasContentDimensions) {
          switch (widget.direction) {
            case HorizontalDirection.left:
              enabled =
                  widget.controller.position.minScrollExtent <
                  widget.controller.position.pixels;
              break;
            case HorizontalDirection.right:
              enabled =
                  widget.controller.position.maxScrollExtent >
                  widget.controller.position.pixels;
              break;
          }
        }

        return AnimatedOpacity(
          opacity: enabled ? 1 : 0,
          duration: const Duration(milliseconds: 200),
          child: ExcludeFocus(
            excluding: !enabled,
            child: IgnorePointer(
              ignoring: !enabled,
              child: MouseRegion(
                onEnter: (event) => setState(() => dimButton = false),
                onExit: (event) => setState(() => dimButton = true),
                child: TweenAnimationBuilder<Color?>(
                  tween: ColorTween(
                    begin: dimTextColor(context, 0.4),
                    end: dimButton
                        ? dimTextColor(context, 0.4)
                        : Theme.of(context).iconTheme.color,
                  ),
                  duration: const Duration(milliseconds: 100),
                  builder: (context, value, child) => IconButton(
                    onPressed: () {
                      int page = widget.controller.page!.round();
                      switch (widget.direction) {
                        case HorizontalDirection.left:
                          page--;
                          break;
                        case HorizontalDirection.right:
                          page++;
                          break;
                      }
                      widget.controller.animateToPage(
                        page,
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeInOut,
                      );
                    },
                    icon: getIcon(),
                    color: value,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
