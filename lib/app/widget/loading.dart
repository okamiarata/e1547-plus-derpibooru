import 'dart:async';

import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

@immutable
class LoadingShellState {
  const LoadingShellState({this.loading = true, this.message, this.error});

  const LoadingShellState.loading({this.loading = true, this.message})
    : error = null;

  const LoadingShellState.error({this.loading = true, required this.error})
    : message = null;

  final bool loading;
  final String? message;
  final Object? error;

  LoadingShellState copyWith({bool? loading, String? message, Object? error}) {
    return LoadingShellState(
      loading: loading ?? this.loading,
      message: message ?? this.message,
      error: error ?? this.error,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LoadingShellState &&
          other.loading == loading &&
          other.message == message &&
          other.error == error);

  @override
  int get hashCode => Object.hash(loading, message, error);

  @override
  String toString() =>
      'LoadingShellState(loading: $loading, message: $message, error: $error)';
}

class LoadingShellController extends ValueNotifier<LoadingShellState> {
  LoadingShellController([LoadingShellState? state])
    : super(state ?? const LoadingShellState());

  bool _disposed = false;
  bool get isDisposed => _disposed;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class _LoadingShellScope extends InheritedNotifier<LoadingShellController> {
  const _LoadingShellScope({
    required LoadingShellController super.notifier,
    required super.child,
  });
}

class LoadingShell extends StatefulWidget {
  const LoadingShell({super.key, required this.child});

  final Widget child;

  static LoadingShellController of(BuildContext context) => maybeOf(context)!;

  static LoadingShellController? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_LoadingShellScope>()
      ?.notifier;

  @override
  State<LoadingShell> createState() => _LoadingShellState();
}

class _LoadingShellState extends State<LoadingShell> {
  final LoadingShellController _controller = LoadingShellController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _LoadingShellScope(
      notifier: _controller,
      child: ValueListenableBuilder(
        valueListenable: _controller,
        builder: (context, state, _) => Stack(
          fit: StackFit.passthrough,
          children: [
            widget.child,
            // §671: a source-switch error stays visible as
            // a banner over the kept section, never hidden
            // behind loading=false nor a black splash.
            if (!state.loading && state.error != null)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  child: Material(
                    color: Theme.of(context).colorScheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        state.error.toString(),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ),
              ),
            if (state.loading)
              Positioned.fill(
                child: Scaffold(
                  body: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(
                          height: 300,
                          child: Center(child: AppIcon(radius: 64)),
                        ),
                        const HexagonalLoadingIndicator(),
                        const SizedBox(height: 16),
                        AnimatedAlign(
                          duration: const Duration(milliseconds: 200),
                          alignment: Alignment.topCenter,
                          heightFactor: state.message == null ? 0 : 1,
                          child: Text(state.message ?? ''),
                        ),
                        AnimatedAlign(
                          duration: const Duration(milliseconds: 200),
                          alignment: Alignment.topCenter,
                          heightFactor: state.error == null ? 0 : 1,
                          child: Text(
                            state.error?.toString() ?? '',
                            style: Theme.of(context).textTheme.bodyMedium!
                                .copyWith(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class LoadingLayer<T> extends StatefulWidget {
  const LoadingLayer({
    super.key,
    required this.future,
    required this.builder,
    this.errorToString,
  });

  final Future<T> future;
  final Widget Function(BuildContext context, T value) builder;
  final String Function(Object error)? errorToString;

  @override
  State<LoadingLayer<T>> createState() => _LoadingLayerState<T>();
}

class _LoadingLayerState<T> extends State<LoadingLayer<T>> {
  late LoadingShellController state;
  late Future<T>? future = widget.future;
  AsyncSnapshot<T>? lastSnapshot;

  /// §650: once the first load completed, a reload (the
  /// traits of a newly switched source) must keep the
  /// built child mounted. The child wraps the Navigator;
  /// swapping it for a blank container unmounted the
  /// Navigator, and remounting replayed MaterialApp's
  /// initialRoute — switching source from Home landed on
  /// the restored section (Subscriptions) instead of
  /// staying in the current section on the new source.
  bool _completedOnce = false;
  T? _lastValue;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    state = LoadingShell.of(context);
  }

  void onSnapshotChanged(AsyncSnapshot<T> snapshot) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      LoadingShellController state = LoadingShell.of(context);

      // §671: even an unchanged snapshot must clear a
      // splash another layer's dispose raised; dedupe
      // used to leave pezuña+hexágono forever on switch.
      if (snapshot != lastSnapshot || state.value.loading) {
        lastSnapshot = snapshot;
        if (snapshot.connectionState == ConnectionState.done) {
          if (snapshot.hasError) {
            // §665: a failed source switch keeps the
            // previous child visible with the error in
            // the shell state — never a black splash
            // with only logo/hexagon and no way out.
            state.value = LoadingShellState(
              loading: false,
              error:
                  widget.errorToString?.call(snapshot.error!) ??
                  snapshot.error.toString(),
            );
          } else {
            state.value = LoadingShellState(
              loading: false,
              message: state.value.message,
            );
          }
        } else if (!_completedOnce) {
          state.value = const LoadingShellState();
        } else {
          // §665: reloading traits for a switched source
          // (Derpibooru→e621) must not cover the app
          // with the splash while it waits; the section
          // stays visible and loads in place.
          state.value = state.value.copyWith(loading: false);
        }
      }
    });
  }

  @override
  void didUpdateWidget(covariant LoadingLayer<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    state = LoadingShell.of(context);
    if (oldWidget.future != widget.future) {
      future = widget.future;
    }
  }

  @override
  void dispose() {
    final capturedState = state;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // §671: disposing one layer (source/tab switch)
      // must never raise the splash over the app; the
      // surviving layer owns loading state.
      if (!capturedState.isDisposed && capturedState.value.loading) {
        capturedState.value = capturedState.value.copyWith(loading: false);
      }
    });
    super.dispose();
  }

  Future<T>? _timedSource;
  Future<T>? _timedFuture;

  /// §665: a hung identity/traits activation ends in an
  /// honest timeout error instead of splash forever.
  Future<T> _withTimeout(Future<T> source) {
    if (!identical(_timedSource, source)) {
      _timedSource = source;
      _timedFuture = source.timeout(
        const Duration(seconds: 25),
        onTimeout: () => throw TimeoutException(
          'Source did not answer in time. Check the '
          'connection and try again.',
        ),
      );
    }
    return _timedFuture!;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _withTimeout(widget.future),
      builder: (context, snapshot) {
        onSnapshotChanged(snapshot);
        if (snapshot.connectionState == ConnectionState.done &&
            !snapshot.hasError) {
          _completedOnce = true;
          _lastValue = snapshot.data;
          return widget.builder(context, snapshot.data as T);
        }
        if (_completedOnce) {
          // Reloading (or a reload error, already surfaced
          // through the loading shell): keep the previous
          // child — and its Navigator stack — mounted.
          return widget.builder(context, _lastValue as T);
        }
        if (snapshot.hasError) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  widget.errorToString?.call(snapshot.error!) ??
                      '${snapshot.error}',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          );
        }
        return Container(color: Theme.of(context).colorScheme.surface);
      },
    );
  }
}

class LoadingCore extends StatefulWidget {
  const LoadingCore({super.key, required this.child});

  final Widget child;

  @override
  State<LoadingCore> createState() => _LoadingCoreState();
}

class _LoadingCoreState extends State<LoadingCore> {
  late LoadingShellController state;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      state = LoadingShell.of(context);
      state.value = state.value.copyWith(loading: false);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    LoadingShellController newState = LoadingShell.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (newState.value != state.value) {
        state = newState;
        state.value = state.value.copyWith(loading: false);
      }
    });
  }

  @override
  void dispose() {
    final capturedState = state;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!capturedState.isDisposed) {
        capturedState.value = capturedState.value.copyWith(loading: true);
      }
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
