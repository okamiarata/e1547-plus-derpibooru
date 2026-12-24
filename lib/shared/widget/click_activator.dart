import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// §949 (Okami 2026-12-24 04:16-04:21 CST, PC): «Ya no
/// reaccionan las pestañas, si las toco no pasa nada»,
/// «Tampoco el boton de + de las pestañas funciona, ni
/// el click derecho», «los botones de modo tampoco
/// reaccionan, no me dejan ir a otras secciones, me
/// obliga a quedarme en streaming». Every dead control
/// is wrapped in a plain-drag [Draggable] (tabs §832,
/// mode icons §394/§605) or a horizontal scroll view
/// (the tab bar): a real mouse click micro-moves, the
/// drag/scroll recognizer wins the gesture arena, and
/// the tap that activates never fires — the control
/// paints, drags, and does nothing on click. This
/// activator listens at the pointer level (outside the
/// arena): a primary-button release within
/// [maxDistance] of the press activates, whatever
/// recognizer won; a real drag travels further and
/// never activates. Pair it with [ClickActivationGuard]
/// when the child also keeps its own onTap/onPressed,
/// so one click never runs the action twice.
class PointerClickActivator extends StatefulWidget {
  const PointerClickActivator({
    super.key,
    required this.onActivate,
    required this.child,
    this.maxDistance = 12,
    this.maxDuration = const Duration(milliseconds: 600),
  });

  final VoidCallback onActivate;
  final Widget child;
  final double maxDistance;
  final Duration maxDuration;

  @override
  State<PointerClickActivator> createState() => _PointerClickActivatorState();
}

class _PointerClickActivatorState extends State<PointerClickActivator> {
  int? _pointer;
  Offset? _downPosition;
  DateTime? _downTime;
  PointerDeviceKind? _kind;

  void _clear() {
    _pointer = null;
    _downPosition = null;
    _downTime = null;
    _kind = null;
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (event) {
      if (event.buttons != kPrimaryButton) return;
      _pointer = event.pointer;
      _downPosition = event.position;
      _downTime = DateTime.now();
      _kind = event.kind;
    },
    onPointerUp: (event) {
      final Offset? down = _downPosition;
      final DateTime? since = _downTime;
      final bool same = event.pointer == _pointer;
      final PointerDeviceKind? kind = _kind;
      _clear();
      if (!same || down == null || since == null) return;
      // §958 (Okami 2026-12-24 10:41 CST, Android):
      // «no me deja salir de streaming, se queda trabado
      // en ese modo». A finger tap jitters further and
      // rests longer than a mouse click; the §949
      // mouse tolerances (12px/600ms) dropped real
      // Android taps on the mode icons, whose only
      // activation was this activator. Touch gets
      // finger tolerances; a real drag still travels
      // past them and never activates.
      final bool touch = kind == PointerDeviceKind.touch;
      final double maxDistance = touch ? 24 : widget.maxDistance;
      final Duration maxDuration = touch
          ? const Duration(milliseconds: 1000)
          : widget.maxDuration;
      if ((event.position - down).distance > maxDistance) return;
      if (DateTime.now().difference(since) > maxDuration) return;
      widget.onActivate();
    },
    onPointerCancel: (_) => _clear(),
    child: widget.child,
  );
}

/// §949: one physical click, one activation — the
/// pointer activator and the child's own tap can both
/// fire for the same click; the second run inside the
/// window is dropped.
class ClickActivationGuard {
  DateTime? _last;

  bool tryRun() {
    final DateTime now = DateTime.now();
    final DateTime? last = _last;
    if (last != null && now.difference(last).inMilliseconds < 400) {
      return false;
    }
    _last = now;
    return true;
  }
}
