import 'dart:math' as math;

import 'package:flutter/material.dart';

/// §1378: in-app replacement for the `like_button` package.
/// §1438 (Okami 2027-01-02 01:41 CST Android build
/// §1407-§1432): tapping FavoriteButton crashed with
/// "Null check operator used on a null value" in
/// AnimationController.stop <- forward, reached from the
/// FavoriteButton onTap closure while the mutation rebuild
/// flipped isLiked (didUpdateWidget -> _play on a controller
/// whose ticker was already gone). The explicit controller
/// is gone entirely: pop/ring is an implicit
/// TweenAnimationBuilder keyed by a pulse counter, so no
/// ticker can be stopped after dispose/deactivate and
/// unmounting mid-like cannot crash; mounted is still
/// checked after the async tap before touching state.
class AnimatedLikeButton extends StatefulWidget {
  const AnimatedLikeButton({
    super.key,
    required this.isLiked,
    required this.likeBuilder,
    required this.onTap,
    this.size = 24,
    this.ringColor = Colors.pink,
  });

  final bool isLiked;
  final Widget Function(bool isLiked) likeBuilder;

  /// Returns the state the button should settle on (the real
  /// account state, never an optimistic guess).
  final Future<bool> Function(bool isLiked) onTap;
  final double size;
  final Color ringColor;

  @override
  State<AnimatedLikeButton> createState() => _AnimatedLikeButtonState();
}

class _AnimatedLikeButtonState extends State<AnimatedLikeButton> {
  late bool _isLiked;
  bool _busy = false;
  int _pulse = 0;

  @override
  void initState() {
    super.initState();
    _isLiked = widget.isLiked;
  }

  @override
  void didUpdateWidget(AnimatedLikeButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Shared state (bar like, another tile) wins over the
    // internal animation state, like §653. No ticker here:
    // build follows this update and the pulse key restarts
    // the implicit animation (§1438).
    if (widget.isLiked != oldWidget.isLiked && widget.isLiked != _isLiked) {
      _isLiked = widget.isLiked;
      if (_isLiked) _pulse++;
    }
  }

  Future<void> _tap() async {
    if (_busy) return;
    _busy = true;
    try {
      final bool result = await widget.onTap(_isLiked);
      if (!mounted) return;
      if (result != _isLiked) {
        setState(() {
          _isLiked = result;
          if (result) _pulse++;
        });
      }
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _tap,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: TweenAnimationBuilder<double>(
          key: ValueKey<int>(_pulse),
          tween: Tween<double>(begin: _pulse == 0 ? 1 : 0, end: 1),
          duration: const Duration(milliseconds: 450),
          builder: (context, t, child) {
            // Pop: shrink briefly, overshoot, settle at 1.
            final double scale = t >= 1
                ? 1
                : 1 + 0.35 * math.sin(t * math.pi) * (1 - t * 0.4);
            return Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                if (t > 0 && t < 1)
                  CustomPaint(
                    size: Size.square(widget.size * 1.6),
                    painter: _RingPainter(progress: t, color: widget.ringColor),
                  ),
                Transform.scale(scale: scale, child: child),
              ],
            );
          },
          child: widget.likeBuilder(_isLiked),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final double radius = (size.width / 2) * progress;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 * (1 - progress) + 0.5
      ..color = color.withValues(alpha: (1 - progress).clamp(0.0, 1.0));
    canvas.drawCircle(size.center(Offset.zero), radius, paint);
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
