import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// A horizontal scroll view whose chip/section row also moves with a
/// plain vertical mouse wheel on desktop.
///
/// Flutter already handles horizontal wheel/trackpad deltas and
/// Shift+wheel. This only claims a vertical mouse-wheel delta while the
/// row can still move in that direction, so at either end the event can
/// continue to an enclosing vertical scrollable. Touch dragging and
/// trackpad scrolling keep their native behaviour.
class HorizontalWheelScrollView extends StatefulWidget {
  const HorizontalWheelScrollView({
    super.key,
    required this.child,
    this.controller,
    this.padding,
    this.physics,
    this.reverse = false,
    this.primary,
    this.clipBehavior = Clip.hardEdge,
  });

  final Widget child;
  final ScrollController? controller;
  final EdgeInsetsGeometry? padding;
  final ScrollPhysics? physics;
  final bool reverse;
  final bool? primary;
  final Clip clipBehavior;

  @override
  State<HorizontalWheelScrollView> createState() =>
      _HorizontalWheelScrollViewState();
}

class _HorizontalWheelScrollViewState extends State<HorizontalWheelScrollView> {
  final ScrollController _ownController = ScrollController();

  ScrollController get _controller => widget.controller ?? _ownController;

  @override
  void dispose() {
    _ownController.dispose();
    super.dispose();
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.kind != PointerDeviceKind.mouse) {
      return;
    }
    final Offset scrollDelta = event.scrollDelta;
    if (scrollDelta.dy == 0 || scrollDelta.dy.abs() <= scrollDelta.dx.abs()) {
      return;
    }
    final ScrollController controller = _controller;
    if (!controller.hasClients) return;
    final ScrollPosition position = controller.position;
    if (widget.physics != null &&
        !widget.physics!.shouldAcceptUserOffset(position)) {
      return;
    }
    final double delta = widget.reverse ? -scrollDelta.dy : scrollDelta.dy;
    final double target = (position.pixels + delta).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (target == position.pixels) return;

    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (!mounted || !controller.hasClients) return;
      controller.position.pointerScroll(delta);
      event.respond(allowPlatformDefault: false);
    });
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerSignal: _onPointerSignal,
    child: SingleChildScrollView(
      controller: _controller,
      scrollDirection: Axis.horizontal,
      padding: widget.padding,
      physics: widget.physics,
      reverse: widget.reverse,
      primary: widget.primary,
      clipBehavior: widget.clipBehavior,
      child: widget.child,
    ),
  );
}

/// Fades the content of a scrollable at every edge it can still scroll towards.
///
/// The fade ramps out over the last [extent] pixels, so a bounce or a fractional
/// offset leaves no fade at all.
class ScrollEdgeFade extends StatefulWidget {
  const ScrollEdgeFade({
    super.key,
    required this.child,
    this.axis = Axis.horizontal,
    this.extent = 24,
  });

  final Widget child;
  final Axis axis;
  final double extent;

  @override
  State<ScrollEdgeFade> createState() => _ScrollEdgeFadeState();
}

class _ScrollEdgeFadeState extends State<ScrollEdgeFade> {
  double _leading = 0;
  double _trailing = 0;

  bool _onMetrics(ScrollMetrics metrics) {
    final leading = (metrics.extentBefore / widget.extent).clamp(0.0, 1.0);
    final trailing = (metrics.extentAfter / widget.extent).clamp(0.0, 1.0);
    if (leading != _leading || trailing != _trailing) {
      setState(() {
        _leading = leading;
        _trailing = trailing;
      });
    }
    return false;
  }

  Shader _shader(Rect bounds) {
    final length = widget.axis == Axis.horizontal
        ? bounds.width
        : bounds.height;
    final stop = (widget.extent / length).clamp(0.0, 0.5);
    return LinearGradient(
      begin: widget.axis == Axis.horizontal
          ? Alignment.centerLeft
          : Alignment.topCenter,
      end: widget.axis == Axis.horizontal
          ? Alignment.centerRight
          : Alignment.bottomCenter,
      colors: [
        Colors.white.withValues(alpha: 1 - _leading),
        Colors.white,
        Colors.white,
        Colors.white.withValues(alpha: 1 - _trailing),
      ],
      stops: [0, stop, 1 - stop, 1],
    ).createShader(bounds);
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: (notification) => _onMetrics(notification.metrics),
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: (notification) => _onMetrics(notification.metrics),
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            // A tear-off would compare equal across builds, and the mask would
            // keep the gradient it was first painted with.
            shaderCallback: (bounds) => _shader(bounds),
            // The mask rect rounds inward on fractional bounds, so the child
            // stops one physical pixel short of it, leaving nothing to paint
            // in a column the mask does not cover.
            child: Padding(
              padding: widget.axis == Axis.horizontal
                  ? EdgeInsets.symmetric(
                      horizontal: 1 / MediaQuery.devicePixelRatioOf(context),
                    )
                  : EdgeInsets.symmetric(
                      vertical: 1 / MediaQuery.devicePixelRatioOf(context),
                    ),
              child: widget.child,
            ),
          ),
        ),
      );
}
