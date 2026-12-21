import 'dart:async';

import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Whether [uri] may load inside the OAuth WebView. The
/// provider callback is intercepted before this is consulted;
/// ordinary web pages (the authorize/login/consent flow and
/// its bot checks) load, while other app schemes never bounce
/// the user out to an external app or browser selector.
bool oauthWebViewMayLoad(Uri uri) =>
    uri.scheme == 'https' ||
    uri.scheme == 'http' ||
    uri.scheme == 'about' ||
    uri.scheme == 'data' ||
    uri.scheme == 'blob';

/// What the desktop OAuth window should do with a navigation.
enum OAuthDesktopNavigation { load, captureCallback, refuse }

/// Desktop navigation decision, made synchronously in the
/// native window's URL-request callback. Polling the committed
/// navigation state alone misses the `fluffyhoof://` callback:
/// an unknown scheme never commits as a page, so the window
/// stayed on the provider site (SoFurry Explore, logged in)
/// and the app never saw the return (desktop 2026-12-08).
OAuthDesktopNavigation oauthDesktopNavigationDecision(
  Uri uri, {
  required bool Function(Uri uri) isCallback,
}) {
  if (isCallback(uri)) return OAuthDesktopNavigation.captureCallback;
  if (oauthWebViewMayLoad(uri)) return OAuthDesktopNavigation.load;
  return OAuthDesktopNavigation.refuse;
}

/// Latest OAuth callback delivered to the app through the OS
/// scheme handler (`fluffyhoof://oauth/...`) while a desktop
/// sign-in page is open. The page consumes it to light its
/// Confirm button; nothing completes or saves until the user
/// taps Confirm (manual confirmation, like website sessions).
final ValueNotifier<Uri?> oauthDesktopCallback = ValueNotifier<Uri?>(null);

/// Routes an OS-delivered OAuth callback to the open desktop
/// sign-in page. Returns false for non-OAuth links.
bool notifyDesktopOAuthCallback(Uri uri) {
  if (uri.scheme != 'fluffyhoof' || uri.host != 'oauth') return false;
  oauthDesktopCallback.value = uri;
  return true;
}

/// Opens an OAuth authorize page inside the app and returns
/// the provider callback URI, or null when the user closes the
/// page first.
///
/// Android/iOS/macOS use the embedded `webview_flutter`
/// WebView. Windows/Linux have no embedded implementation, so
/// they use the app's native desktop WebView window (WebView2 /
/// WebKitGTK) and watch its navigation state for the callback.
/// Either way the authorize page never opens in an external
/// browser, and the callback (`fluffyhoof://oauth/...`) is
/// intercepted here instead of being handed to the OS.
Future<Uri?> showOAuthWebView(
  BuildContext context, {
  required String title,
  required Uri authorizeUri,
  required bool Function(Uri uri) isCallback,
  bool manualConfirm = true,
}) => Navigator.of(context).push<Uri>(
  MaterialPageRoute(
    builder: (context) => OAuthWebViewPage(
      title: title,
      authorizeUri: authorizeUri,
      isCallback: isCallback,
      manualConfirm: manualConfirm,
    ),
  ),
);

class OAuthWebViewPage extends StatefulWidget {
  const OAuthWebViewPage({
    super.key,
    required this.title,
    required this.authorizeUri,
    required this.isCallback,
    this.manualConfirm = true,
  });

  final String title;
  final Uri authorizeUri;
  final bool Function(Uri uri) isCallback;

  /// §676: false only for embedded help/signup pages
  /// with no callback to confirm.
  final bool manualConfirm;

  @override
  State<OAuthWebViewPage> createState() => _OAuthWebViewPageState();
}

class _OAuthWebViewPageState extends State<OAuthWebViewPage> {
  WebViewController? _controller;
  Webview? _desktopWebview;
  Timer? _desktopPoll;
  StreamSubscription<WebviewLoadError>? _desktopLoadErrors;
  bool _finished = false;
  bool _loading = true;
  bool _desktopClosed = false;
  String? _error;

  /// Callback captured on desktop, waiting for the user's
  /// Confirm tap. The button stays opaque/disabled while this
  /// is null — the visible detection monitor Okami asked for —
  /// and lights when a real callback arrives. Nothing is
  /// exchanged or saved before Confirm.
  Uri? _pendingCallback;

  // §853: Back/Confirm bar inside the desktop window.
  DesktopCaptureBar? _captureBar;

  @override
  void initState() {
    super.initState();
    if (philomenaDesktopWebView) {
      oauthDesktopCallback.value = null;
      oauthDesktopCallback.addListener(_onDesktopCallback);
      unawaited(_openDesktopWebview());
    }
  }

  void _onDesktopCallback() {
    final Uri? uri = oauthDesktopCallback.value;
    if (uri == null) return;
    oauthDesktopCallback.value = null;
    if (widget.isCallback(uri)) _captureCallback(uri);
  }

  void _captureCallback(Uri uri) {
    if (_finished || _pendingCallback != null) return;
    if (mounted) {
      setState(() {
        _pendingCallback = uri;
        _loading = false;
        _error = null;
      });
    } else {
      _pendingCallback = uri;
    }
    // §853: light the window bar's Confirm and raise
    // the app once; saving still waits for the tap.
    unawaited(_captureBar?.setReady(_desktopWebview, true));
  }

  @override
  void dispose() {
    oauthDesktopCallback.removeListener(_onDesktopCallback);
    _desktopPoll?.cancel();
    unawaited(_desktopLoadErrors?.cancel());
    final Webview? webview = _desktopWebview;
    _desktopWebview = null;
    if (webview != null) {
      unawaited(webview.close().catchError((Object _) {}));
    }
    super.dispose();
  }

  WebViewController _createController() {
    final WebViewController controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Theme.of(context).colorScheme.surface)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (NavigationRequest request) {
            final Uri? uri = Uri.tryParse(request.url);
            if (uri != null && widget.isCallback(uri)) {
              // §676: capture only — the checkmark below
              // completes sign-in, never auto-close/save.
              _captureCallback(uri);
              return NavigationDecision.prevent;
            }
            if (uri == null || !oauthWebViewMayLoad(uri)) {
              _showError(
                'That link cannot open inside the sign-in page. '
                'Finish signing in here, or close this page and '
                'try again.',
              );
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onPageStarted: (String url) {
            final Uri? uri = Uri.tryParse(url);
            if (uri != null && widget.isCallback(uri)) {
              _captureCallback(uri);
              return;
            }
            if (mounted && !_finished) {
              setState(() {
                _loading = true;
                _error = null;
              });
            }
          },
          onPageFinished: (String url) {
            final Uri? uri = Uri.tryParse(url);
            if (uri != null && widget.isCallback(uri)) {
              _captureCallback(uri);
              return;
            }
            if (mounted && !_finished) {
              setState(() => _loading = false);
            }
          },
          onWebResourceError: (WebResourceError error) {
            // Subresource failures (a tracker, an avatar) must
            // not bury a working sign-in form; only a failed
            // main-frame load is shown, and the page stays open
            // so the user can retry or close it.
            if (error.isForMainFrame != true) return;
            _showError(
              'The sign-in page could not load '
              '(${error.description}). Check the connection and '
              'try again, or close this page.',
            );
          },
        ),
      );
    // Native default user agent on purpose: providers and bot
    // checks treat the app agent worse than a real browser
    // agent, exactly like the website-session capture pages.
    unawaited(controller.loadRequest(widget.authorizeUri));
    return controller;
  }

  Future<void> _openDesktopWebview() async {
    final ThemeData theme = Theme.of(context);
    try {
      if (!await WebviewWindow.isWebviewAvailable()) {
        _showError(
          'The WebView2 runtime is not installed on this '
          'computer, so the sign-in window cannot open. Install '
          '"Microsoft Edge WebView2 Runtime" from Microsoft and '
          'try again.',
        );
        return;
      }
      final Webview webview = await WebviewWindow.create(
        configuration: CreateConfiguration(
          title: 'FluffyHoofs — ${widget.title}',
          brightness: theme.brightness,
          windows: WindowsWebviewOptions(
            userDataFolder: await philomenaDesktopWebView2UserDataFolder(),
          ),
        ),
      );
      if (!mounted || _finished) {
        await webview.close();
        return;
      }
      _desktopWebview = webview;
      _desktopClosed = false;
      // Intercept the callback synchronously, before the
      // WebView tries to load an unknown scheme (which never
      // commits, so navigation-state polling missed it).
      await webview.setOnUrlRequestCallback((String url) {
        final Uri? uri = Uri.tryParse(url);
        if (uri == null) return false;
        return switch (oauthDesktopNavigationDecision(
          uri,
          isCallback: widget.isCallback,
        )) {
          OAuthDesktopNavigation.load => true,
          OAuthDesktopNavigation.captureCallback => () {
            _captureCallback(uri);
            return false;
          }(),
          OAuthDesktopNavigation.refuse => () {
            _showError(
              'That link cannot open inside the sign-in window. '
              'Finish signing in there, or close this page and '
              'try again.',
            );
            return false;
          }(),
        };
      });
      _desktopLoadErrors = webview.onLoadError.listen((error) {
        final Uri? uri = Uri.tryParse(error.url);
        if (uri != null && widget.isCallback(uri)) {
          _captureCallback(uri);
        }
      });
      webview.onClose.then((_) {
        // Closing the native window does not cancel by itself:
        // a callback may already be captured (Confirm still
        // pending) or arrive through the OS scheme handler.
        // This page's X is the cancel. The window can reopen.
        if (_finished || !mounted) return;
        _desktopPoll?.cancel();
        _desktopPoll = null;
        if (identical(_desktopWebview, webview)) _desktopWebview = null;
        setState(() => _desktopClosed = true);
      });
      _captureBar = DesktopCaptureBar(
        onConfirm: () {
          final Uri? pending = _pendingCallback;
          if (pending == null) {
            bringFluffyHoofsToFront();
          } else {
            _finish(pending);
          }
        },
        confirmLabel: context.tr('Confirm session'),
        backLabel: context.tr('Back to FluffyHoofs'),
        waitingLabel: context.tr('Sign in here, then confirm'),
        readyLabel: context.tr('Session detected'),
        background: theme.colorScheme.surface,
        foreground: theme.colorScheme.onSurface,
        accent: theme.colorScheme.primary,
      );
      await _captureBar!.install(webview);
      await webview.launch(widget.authorizeUri.toString());
      _desktopPoll?.cancel();
      _desktopPoll = Timer.periodic(
        const Duration(milliseconds: 500),
        (_) => _pollDesktopWebview(),
      );
      _pollDesktopWebview();
      if (mounted && !_finished) {
        setState(() => _loading = false);
      }
    } on Object catch (e) {
      _showError(
        'The sign-in window could not open ($e). On Linux this '
        'usually means WebKitGTK is missing: install '
        'libwebkit2gtk-4.1-0 for your distribution and try again.',
      );
    }
  }

  void _pollDesktopWebview() {
    final Webview? webview = _desktopWebview;
    if (webview == null || _finished) return;
    final String? url = webview.navigationState.value.url;
    if (url == null) return;
    final Uri? uri = Uri.tryParse(url);
    if (uri != null && widget.isCallback(uri)) {
      _captureCallback(uri);
    }
  }

  /// Reopens the authorize page: in the same window when it is
  /// still open (the provider login landed on its home/Explore
  /// page instead of returning — now signed in there, a second
  /// authorize pass reaches consent/callback), or in a fresh
  /// window when the user closed it.
  Future<void> _retryDesktopAuthorize() async {
    if (_finished || _pendingCallback != null) return;
    final Webview? webview = _desktopWebview;
    if (webview == null || _desktopClosed) {
      await _openDesktopWebview();
      return;
    }
    try {
      await webview.launch(widget.authorizeUri.toString());
    } on Object catch (e) {
      _showError('The sign-in page could not reopen ($e). Try again.');
    }
  }

  void _showError(String message) {
    if (!mounted || _finished) return;
    setState(() {
      _loading = false;
      _error = message;
    });
  }

  void _finish(Uri? callback) {
    if (_finished) return;
    _finished = true;
    _desktopPoll?.cancel();
    final Webview? webview = _desktopWebview;
    _desktopWebview = null;
    if (webview != null) {
      unawaited(webview.close().catchError((Object _) {}));
    }
    if (mounted) {
      Navigator.of(context).pop(callback);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool desktop = philomenaDesktopWebView;
    return Scaffold(
      appBar: AppBar(
        leading: const PageCloseButton(),
        title: Text(widget.title),
      ),
      // §604: Confirm/WebView end above the playback bar.
      body: PlaybackBodyPadding(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_loading) const LinearProgressIndicator(),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            Expanded(
              child: desktop
                  ? Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            context.tr(
                              'Finish signing in in the window that just opened. When FluffyHoofs detects the provider sending you back, the Confirm button lights up — tap it to complete the sign-in. Nothing is saved before you confirm. If the provider lands on its home page instead, use "Retry sign-in page" now that you are signed in there.',
                            ),
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Icon(
                                _pendingCallback != null
                                    ? Icons.check_circle
                                    : Icons.warning_amber,
                                size: 18,
                                color: _pendingCallback != null
                                    ? Theme.of(context).colorScheme.primary
                                    : Theme.of(context).colorScheme.error,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  _pendingCallback != null
                                      ? 'Sign-in detected — tap Confirm '
                                            'to complete it'
                                      : 'Waiting for the provider to '
                                            'send you back…',
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 24),
                          Opacity(
                            opacity: _pendingCallback != null ? 1 : 0.35,
                            child: FilledButton.icon(
                              onPressed: _pendingCallback == null
                                  ? null
                                  : () => _finish(_pendingCallback),
                              icon: const Icon(Icons.check),
                              label: Text(context.tr('Confirm session')),
                            ),
                          ),
                          const SizedBox(height: 8),
                          OutlinedButton(
                            onPressed: _pendingCallback == null
                                ? () => unawaited(_retryDesktopAuthorize())
                                : null,
                            child: Text(
                              _desktopClosed
                                  ? 'Reopen sign-in window'
                                  : 'Retry sign-in page',
                            ),
                          ),
                        ],
                      ),
                    )
                  : WebViewWidget(
                      controller: _controller ??= _createController(),
                    ),
            ),
            if (!desktop && widget.manualConfirm)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Opacity(
                  opacity: _pendingCallback != null ? 1 : 0.35,
                  child: FilledButton.icon(
                    onPressed: _pendingCallback == null
                        ? null
                        : () => _finish(_pendingCallback),
                    icon: const Icon(Icons.check),
                    label: Text(context.tr('Confirm session')),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
