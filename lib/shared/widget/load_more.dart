import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

class LoadMoreFooter extends StatelessWidget {
  const LoadMoreFooter({
    super.key,
    required this.state,
    this.label,
    this.onRetry,
  });

  final HexagonState state;
  final Widget? label;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 10,
      children: [
        HexagonalLoadingIndicator(state: state, size: 36),
        if (label != null || onRetry != null)
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              if (label case final label?)
                DefaultTextStyle.merge(
                  style: TextStyle(fontSize: 14, color: dimTextColor(context)),
                  child: label,
                ),
              if (onRetry case final onRetry?) RetryButton(onPressed: onRetry),
            ],
          ),
      ],
    ),
  );
}

class RetryButton extends StatelessWidget {
  const RetryButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 36),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        foregroundColor: dimTextColor(context, 0.87),
        side: BorderSide(color: AppStyle.of(context).outline),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppStyle.of(context).smallRadius),
        ),
      ),
      child: Text(context.tr('Retry')),
    );
  }
}

/// §451: automatic pagination footer, like Gallery — no
/// "Load more" button. When this footer scrolls near the
/// viewport (or is already there because the page is short
/// or filtered down), it asks for the next page itself and
/// shows the loading hexagon; a failed page stops here with
/// Retry instead of looping. Works as a grid/list cell, a
/// sliver adapter and inside an eager Column (position is
/// checked against the viewport, not just build order).
class AutoLoadMoreFooter extends StatefulWidget {
  const AutoLoadMoreFooter({
    super.key,
    required this.onLoadMore,
    this.loading = false,
    this.error,
    this.onRetry,
    this.threshold = 600,
  });

  final VoidCallback onLoadMore;
  final bool loading;
  final Object? error;
  final VoidCallback? onRetry;

  /// How far below the viewport the footer may be and still
  /// prefetch, matching Gallery's scroll-ahead feel.
  final double threshold;

  @override
  State<AutoLoadMoreFooter> createState() => _AutoLoadMoreFooterState();
}

class _AutoLoadMoreFooterState extends State<AutoLoadMoreFooter> {
  ScrollPosition? _position;
  bool _requested = false;
  bool _checkScheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ScrollPosition? position = Scrollable.maybeOf(context)?.position;
    if (!identical(position, _position)) {
      _position?.removeListener(_scheduleCheck);
      _position = position;
      _position?.addListener(_scheduleCheck);
    }
    _scheduleCheck();
  }

  @override
  void didUpdateWidget(AutoLoadMoreFooter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.loading && !widget.loading) ||
        (oldWidget.error != null && widget.error == null)) {
      // The page landed (or the error cleared): if the
      // footer is still near the viewport — short or
      // filtered page — keep filling automatically.
      _requested = false;
    }
    _scheduleCheck();
  }

  @override
  void dispose() {
    _position?.removeListener(_scheduleCheck);
    super.dispose();
  }

  void _scheduleCheck() {
    if (_checkScheduled) return;
    _checkScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkScheduled = false;
      _check();
    });
  }

  void _check() {
    if (!mounted || _requested || widget.loading || widget.error != null) {
      return;
    }
    final RenderObject? render = context.findRenderObject();
    if (render is! RenderBox || !render.attached || !render.hasSize) return;
    final double top = render.localToGlobal(Offset.zero).dy;
    final double viewport = MediaQuery.sizeOf(context).height;
    if (top <= viewport + widget.threshold) {
      _requested = true;
      widget.onLoadMore();
    }
  }

  @override
  Widget build(BuildContext context) {
    _scheduleCheck();
    if (widget.error != null) {
      return LoadMoreFooter(
        state: HexagonState.failed,
        label: Text(context.tr('Failed to load')),
        onRetry: () {
          _requested = true;
          (widget.onRetry ?? widget.onLoadMore)();
        },
      );
    }
    return const LoadMoreFooter(state: HexagonState.loading);
  }
}
