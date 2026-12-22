import 'dart:async';

import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_sub/flutter_sub.dart';

class ScaffoldFrameController extends ValueNotifier<bool> {
  ScaffoldFrameController({bool visible = false}) : super(visible);

  Timer? frameToggler;
  set visible(bool value) => this.value = value;
  bool get visible => value;

  void showFrame({Duration? duration}) =>
      toggleFrame(shown: true, duration: duration);

  void hideFrame({Duration? duration}) =>
      toggleFrame(shown: false, duration: duration);

  void toggleFrame({bool? shown, Duration? duration}) {
    bool result = shown ?? !visible;

    frameToggler?.cancel();
    void toggle() {
      visible = result;
    }

    if (duration == null) {
      toggle();
    } else {
      frameToggler = Timer(duration, toggle);
    }
  }

  void cancel() => frameToggler?.cancel();

  @override
  void dispose() {
    cancel();
    super.dispose();
  }
}

class ScaffoldFrame extends StatelessWidget {
  const ScaffoldFrame({super.key, required this.child, this.controller});

  final Widget child;
  final ScaffoldFrameController? controller;

  static ScaffoldFrameController of(BuildContext context) => maybeOf(context)!;

  static ScaffoldFrameController? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_ScaffoldFrameData>()
      ?.notifier;

  @override
  Widget build(BuildContext context) => SubDefault<ScaffoldFrameController>(
    value: controller,
    create: () => ScaffoldFrameController(),
    builder: (context, controller) =>
        _ScaffoldFrameData(controller: controller, child: child),
  );
}

class _ScaffoldFrameData extends InheritedNotifier<ScaffoldFrameController> {
  const _ScaffoldFrameData({
    required super.child,
    required ScaffoldFrameController controller,
  }) : super(notifier: controller);
}

class ScaffoldFrameChild extends StatelessWidget {
  const ScaffoldFrameChild({super.key, required this.child, this.shown});

  final bool? shown;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    ScaffoldFrameController? controller = ScaffoldFrame.maybeOf(context);
    bool shown = this.shown ?? controller?.visible ?? true;

    Widget body() {
      return AnimatedOpacity(
        opacity: shown ? 1 : 0,
        duration: defaultAnimationDuration,
        child: ExcludeFocus(
          excluding: !shown,
          child: IgnorePointer(ignoring: !shown, child: child),
        ),
      );
    }

    if (controller != null) {
      return AnimatedBuilder(
        animation: controller,
        builder: (context, child) => body(),
        child: child,
      );
    } else {
      return body();
    }
  }
}

class ScaffoldFrameAppBar extends StatelessWidget with AppBarBuilderWidget {
  const ScaffoldFrameAppBar({super.key, required this.child});

  @override
  final PreferredSizeWidget child;

  @override
  Widget build(BuildContext context) => ScaffoldFrameChild(child: child);
}

class ScaffoldFrameSystemUI extends StatefulWidget {
  const ScaffoldFrameSystemUI({super.key, required this.child});

  final Widget child;

  @override
  State<ScaffoldFrameSystemUI> createState() => _ScaffoldFrameSystemUIState();
}

class _ScaffoldFrameSystemUIState extends State<ScaffoldFrameSystemUI>
    with DefaultRouteAware<ScaffoldFrameSystemUI> {
  late RouterDrawerController navigation;
  // §799: counted hold, shared with the playback
  // fullscreen page; never write the counter absolutely.
  final FullscreenMenuHide _menuHide = FullscreenMenuHide();

  // §910: captured in didChangeDependencies — a
  // fullscreen page in the split secondary panel must
  // not hide the primary panel's collapsed menu.
  bool _hideApplies = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _hideApplies = fullscreenMenuHideApplies(context);
  }

  void _syncMenuHidden(bool frameVisible) =>
      _menuHide.set(!frameVisible && _hideApplies);

  Future<void> toggleFrame(bool shown) async {
    if (shown) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    } else {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersive);
    }
  }

  @override
  void initState() {
    super.initState();
    SystemChrome.setSystemUIChangeCallback((shown) async {
      ScaffoldFrameController controller = ScaffoldFrame.of(context);
      if (controller.visible != shown) {
        controller.toggleFrame(shown: shown);
      }
    });
  }

  @override
  void didPop() {
    // §880: leaving fullscreen restores the collapsed
    // menu at pop time, not only at dispose — the
    // page underneath must never come back menu-less.
    _syncMenuHidden(true);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  @override
  void didPushNext() {
    // §880: another route covers this fullscreen page;
    // its hold must not hide the menu on that route.
    _syncMenuHidden(true);
  }

  @override
  void didPopNext() {
    // Back on top: re-apply the frame's own state.
    if (mounted) {
      _syncMenuHidden(ScaffoldFrame.of(context).visible);
    }
  }

  @override
  void dispose() {
    _syncMenuHidden(true);
    SystemChrome.setSystemUIChangeCallback(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SubListener(
      initialize: true,
      listenable: ScaffoldFrame.of(context),
      listener: () {
        final bool visible = ScaffoldFrame.of(context).visible;
        _syncMenuHidden(visible);
        toggleFrame(visible);
      },
      builder: (context) => widget.child,
    );
  }
}
