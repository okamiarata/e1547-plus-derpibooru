import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

class IconMessage extends StatelessWidget {
  const IconMessage({
    super.key,
    this.direction = Axis.vertical,
    required this.title,
    required this.icon,
    this.action,
  });

  final Axis direction;
  final Widget title;
  final Widget icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Flex(
            direction: direction,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.all(20),
                child: Theme(
                  data: Theme.of(context).copyWith(
                    iconTheme: Theme.of(context).iconTheme.copyWith(size: 32),
                  ),
                  child: icon,
                ),
              ),
              Padding(padding: const EdgeInsets.only(bottom: 8), child: title),
            ],
          ),
          if (action != null) action!,
        ],
      ),
    );
  }
}

/// §395: a sign-in error gets a Sign in button for that
/// source (the active identity of this panel), opening
/// its direct sign-in (§364) and retrying on return —
/// never only an error text telling the user to go sign
/// in somewhere else. Non-session errors render nothing.
class SignInErrorButton extends StatelessWidget {
  const SignInErrorButton({
    super.key,
    required this.errorText,
    this.onRetry,
    this.identity,
  });

  final String errorText;
  final VoidCallback? onRetry;

  /// §621: the exact account whose load failed (a
  /// Multimedia source page can differ from the active
  /// Gallery account). Null = the panel's active identity.
  final Identity? identity;

  /// The plain text of an error title widget, when it is a
  /// [Text]; anything else cannot be classified.
  static String textOf(Widget? widget) =>
      widget is Text ? widget.data ?? '' : '';

  @override
  Widget build(BuildContext context) {
    if (!sessionErrorNeedsSignIn(errorText)) {
      return const SizedBox.shrink();
    }
    Identity? identity = this.identity;
    if (identity == null) {
      try {
        identity = context.read<IdentityClient>().identity;
      } on Object {
        identity = null;
      }
    }
    if (identity == null) return const SizedBox.shrink();
    final Identity target = identity;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: FilledButton.tonalIcon(
        onPressed: () async {
          await openIdentitySignIn(context, target);
          onRetry?.call();
        },
        icon: const Icon(Icons.login),
        label: Text(context.tr('Sign in')),
      ),
    );
  }
}

/// §1132: opens the website-session capture by itself
/// on PC when a load fails asking for sign-in (Okami
/// 2026-12-28 11:13 CST). Once per source+error per
/// app run: cancelling, or returning with the load
/// still failing, never reopens it in a loop — the
/// manual Sign in button on the error card stays.
/// Confirm still only enables on a real session and
/// saving is still only Okami's tap (§1095/§1109);
/// guest-valid and guest-only sources never reach
/// here because their errors do not ask for sign-in
/// or they offer no sign-in at all.
class AutoWebSessionOpener extends StatefulWidget {
  const AutoWebSessionOpener({
    super.key,
    required this.errorText,
    this.identity,
    this.resolveIdentity,
    this.openOverride,
    this.keyOverride,
    this.onReturn,
    required this.child,
  });

  final String errorText;
  final Identity? identity;
  final Future<Identity?> Function()? resolveIdentity;

  /// §1132: Streaming sources sign in through their
  /// own page, not an [Identity]; the opener still
  /// guards once-per-source+error for them.
  final Future<void> Function()? openOverride;
  final String? keyOverride;
  final VoidCallback? onReturn;
  final Widget child;

  static final Set<String> _opened = <String>{};

  /// Test seam: forget which captures auto-opened.
  static void resetOpenedForTest() => _opened.clear();

  @override
  State<AutoWebSessionOpener> createState() => _AutoWebSessionOpenerState();
}

class _AutoWebSessionOpenerState extends State<AutoWebSessionOpener> {
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    _maybeOpen();
  }

  @override
  void didUpdateWidget(AutoWebSessionOpener oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.errorText != widget.errorText) _maybeOpen();
  }

  void _maybeOpen() {
    if (_scheduled) return;
    if (!autoWebSessionShouldOpen(
      isDesktop: philomenaDesktopWebView,
      errorText: widget.errorText,
      alreadyOpened: false,
    )) {
      return;
    }
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _scheduled = false;
      if (!mounted) return;
      Identity? identity = widget.identity;
      if (widget.openOverride == null) {
        identity ??= await widget.resolveIdentity?.call();
      }
      if (!mounted) return;
      if (identity == null && widget.openOverride == null) return;
      final String key =
          widget.keyOverride ??
          autoWebSessionKey(
            host: identity!.host,
            username: identity.username,
            errorText: widget.errorText,
          );
      if (!autoWebSessionShouldOpen(
        isDesktop: philomenaDesktopWebView,
        errorText: widget.errorText,
        alreadyOpened: AutoWebSessionOpener._opened.contains(key),
      )) {
        return;
      }
      AutoWebSessionOpener._opened.add(key);
      if (widget.openOverride != null) {
        await widget.openOverride!();
      } else {
        await openIdentitySignIn(context, identity!);
      }
      if (mounted) widget.onReturn?.call();
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// §618: unified grey session/error alert — theme grey
/// surface, vector icon, direct Sign in action. Never a
/// red alert for an expired session.
class SessionErrorCard extends StatelessWidget {
  const SessionErrorCard({
    super.key,
    required this.title,
    required this.message,
    this.onRetry,
    this.onSignIn,
    this.signInLabel = 'Sign in',
  });

  final String title;
  final String message;
  final VoidCallback? onRetry;
  final VoidCallback? onSignIn;
  final String signInLabel;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.surfaceContainerHighest,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: Icon(
              Icons.warning_amber_outlined,
              color: scheme.onSurfaceVariant,
            ),
            title: Text(title),
            subtitle: Text(message),
          ),
          // §621: Retry and the direct Sign in sit side
          // by side — never Retry alone with instructions
          // to go sign in somewhere else.
          if (onRetry != null || onSignIn != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Row(
                children: [
                  if (onRetry != null)
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: onRetry,
                        icon: const Icon(Icons.refresh),
                        label: Text(context.tr('Retry')),
                      ),
                    ),
                  if (onRetry != null && onSignIn != null)
                    const SizedBox(width: 8),
                  if (onSignIn != null)
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: onSignIn,
                        icon: const Icon(Icons.login),
                        label: Text(context.tr(signInLabel)),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

enum LoadingPageState { loading, empty, error, done }

class LoadingPage extends StatelessWidget {
  const LoadingPage({
    super.key,
    required this.child,
    this.isError = false,
    this.isLoading = false,
    this.isEmpty = false,
    this.isBuilt,
    this.pageBuilder,
    this.loadingBuilder,
    this.skeleton,
    this.onEmpty,
    this.onError,
    required this.onRetry,
  });

  final WidgetBuilder child;
  final WidgetBuilder? skeleton;
  final Widget Function(BuildContext context, WidgetBuilder child)? pageBuilder;
  final Widget Function(BuildContext context, WidgetBuilder child)?
  loadingBuilder;

  /// Title shown inside the empty state's [IconMessage].
  final Widget? onEmpty;

  /// Title shown inside the failed state's [IconMessage].
  final Widget? onError;

  final VoidCallback? onRetry;
  final bool isLoading;
  final bool isEmpty;
  final bool isError;
  final bool? isBuilt;

  @override
  Widget build(BuildContext context) {
    LoadingPageState state = isBuilt ?? true
        ? LoadingPageState.done
        : LoadingPageState.loading;
    if (isEmpty) {
      if (isLoading) {
        state = LoadingPageState.loading;
      } else if (isError) {
        state = LoadingPageState.error;
      } else {
        state = LoadingPageState.empty;
      }
    }

    if (skeleton case final skeleton? when state == LoadingPageState.loading) {
      return SkeletonPage(child: Builder(builder: skeleton));
    }

    Widget content(BuildContext context) {
      switch (state) {
        case LoadingPageState.loading:
          return const Center(child: HexagonalLoadingIndicator());
        case LoadingPageState.error:
          return IconMessage(
            icon: const Icon(Icons.warning_amber_outlined),
            title: onError ?? Text(context.tr('Failed to load')),
            action: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SignInErrorButton(
                  errorText: SignInErrorButton.textOf(onError),
                  onRetry: onRetry,
                ),
                PagedChildBuilderRetryButton(onRetry),
              ],
            ),
          );
        case LoadingPageState.empty:
          return IconMessage(
            icon: const Icon(Icons.clear),
            title: onEmpty ?? Text(context.tr('Nothing to see here')),
          );
        case LoadingPageState.done:
          return child(context);
      }
    }

    Widget body() {
      Widget? body;
      if (pageBuilder != null) {
        body = pageBuilder!(context, content);
      }
      if (loadingBuilder != null && state != LoadingPageState.done) {
        body = loadingBuilder!(context, content);
      }
      return body ?? content(context);
    }

    return Material(
      type: state == LoadingPageState.done
          ? MaterialType.transparency
          : MaterialType.canvas,
      child: body(),
    );
  }
}

class AsyncLoadingPage<T> extends StatelessWidget {
  const AsyncLoadingPage({
    super.key,
    required this.snapshot,
    required this.builder,
    this.title,
    this.isEmpty,
    this.isBuilt,
    this.onEmpty,
    this.onError,
  });

  final Widget Function(BuildContext context, T value) builder;
  final Widget? title;
  final Widget? onEmpty;
  final Widget? onError;
  final bool? isEmpty;
  final bool? isBuilt;
  final AsyncSnapshot<T> snapshot;

  @override
  Widget build(BuildContext context) {
    return LoadingPage(
      child: (context) => builder(context, snapshot.data as T),
      loadingBuilder: (context, child) => Scaffold(
        appBar: title != null
            ? AppBar(leading: const PageCloseButton(), title: title)
            : null,
        body: child(context),
      ),
      isLoading: snapshot.connectionState != ConnectionState.done,
      isError: snapshot.hasError,
      isEmpty: isEmpty ?? snapshot.connectionState != ConnectionState.done,
      isBuilt: isBuilt,
      onEmpty: onEmpty,
      onError: onError,
      onRetry: null,
    );
  }
}

class FutureLoadingPage<T> extends StatelessWidget {
  const FutureLoadingPage({
    super.key,
    required this.future,
    required this.builder,
    this.title,
    this.isEmpty,
    this.isBuilt,
    this.onEmpty,
    this.onError,
  });

  final Widget Function(BuildContext context, T value) builder;
  final Widget? title;
  final Widget? onEmpty;
  final Widget? onError;
  final bool? isEmpty;
  final bool? isBuilt;
  final Future<T> future;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: future,
      builder: (context, snapshot) => AsyncLoadingPage(
        snapshot: snapshot,
        title: title,
        isEmpty: isEmpty,
        isBuilt: isBuilt,
        onEmpty: onEmpty,
        onError: onError,
        builder: builder,
      ),
    );
  }
}

/// §669: silent-refresh future builder for Homes/sections
/// whose data reloads on every repository version bump
/// (a like, a mark, a count). The first load shows the
/// hexagon; later reloads keep painting the last data in
/// place — no hexagon, no unmounted list, no lost scroll,
/// no sections appearing/disappearing under the finger.
/// A reload error with data on screen keeps the data; the
/// error surface only shows when nothing ever loaded.
class KeepLastDataFutureBuilder<T> extends StatefulWidget {
  const KeepLastDataFutureBuilder({
    super.key,
    required this.future,
    required this.builder,
    this.errorBuilder,
  });

  final Future<T> future;
  final Widget Function(BuildContext context, T data) builder;
  final Widget Function(BuildContext context, Object error)? errorBuilder;

  @override
  State<KeepLastDataFutureBuilder<T>> createState() =>
      _KeepLastDataFutureBuilderState<T>();
}

class _KeepLastDataFutureBuilderState<T>
    extends State<KeepLastDataFutureBuilder<T>> {
  T? _data;
  bool _hasData = false;
  Object? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _subscribe(widget.future);
  }

  @override
  void didUpdateWidget(KeepLastDataFutureBuilder<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.future != widget.future) _subscribe(widget.future);
  }

  void _subscribe(Future<T> future) {
    final int generation = ++_generation;
    future.then(
      (T data) {
        if (!mounted || generation != _generation) return;
        setState(() {
          _data = data;
          _hasData = true;
          _error = null;
        });
      },
      onError: (Object error) {
        if (!mounted || generation != _generation) return;
        // Keep last data on screen; only surface the error
        // when nothing has loaded yet.
        if (!_hasData) setState(() => _error = error);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_hasData) return widget.builder(context, _data as T);
    final Object? error = _error;
    if (error != null) {
      return widget.errorBuilder?.call(context, error) ??
          IconMessage(
            icon: const Icon(Icons.warning_amber),
            title: Text(context.tr('Failed to load')),
          );
    }
    return const Center(child: HexagonalLoadingIndicator());
  }
}
