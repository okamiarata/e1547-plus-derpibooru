import 'dart:math' as math;

import 'package:flutter/material.dart';

/// §1378: in-app replacement for the `like_button` package.
///
/// The package created a fresh [AnimationController] inside
/// `didUpdateWidget` whenever its duration check tripped, and
/// `createTicker` then read `State.context` on a state whose
/// element was already gone (Android: "Null check operator
/// used on a null value" in TickerProviderStateMixin, reached
/// from FavoriteButton.build). This button creates its one
/// controller in [State.initState] only, disposes it in
/// [State.dispose], never creates a ticker while updating,
/// and checks [State.mounted] after the async tap before
/// touching state — so unmounting mid-like (source switch,
/// tile recycle, detail close) cannot crash.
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

class _AnimatedLikeButtonState extends State<AnimatedLikeButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late bool _isLiked;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _isLiked = widget.isLiked;
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 450),
    );
  }

  @override
  void didUpdateWidget(AnimatedLikeButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Shared state (bar like, another tile) wins over the
    // internal animation state, like §653.
    if (widget.isLiked != oldWidget.isLiked && widget.isLiked != _isLiked) {
      _isLiked = widget.isLiked;
      if (_isLiked) _play();
    }
  }

  void _play() {
    if (!_controller.isAnimating) {
      _controller.forward(from: 0);
    }
  }

  Future<void> _tap() async {
    if (_busy) return;
    _busy = true;
    try {
      final bool result = await widget.onTap(_isLiked);
      if (!mounted) return;
      if (result != _isLiked) {
        setState(() => _isLiked = result);
        if (result) _play();
      }
    } finally {
      _busy = false;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _tap,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            final double t = _controller.value;
            // Pop: shrink briefly, overshoot, settle at 1.
            final double scale = t == 0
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
