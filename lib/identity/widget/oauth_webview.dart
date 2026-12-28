import 'dart:async';

import 'package:e1547/logs/logs.dart' show Logger;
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

/// What the desktop OAuth WebView should do with a navigation.
enum OAuthDesktopNavigation { load, captureCallback, refuse }

/// Desktop navigation decision, made synchronously in the
/// inline WebView's navigation callback so the
/// `fluffyhoof://` callback is captured before it can leave
/// the app (desktop 2026-12-08).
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
/// WebView. Windows/Linux use the §1074 inline desktop WebView
/// (WebView2 / bundled WPE WebKit) in this same page.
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
  final InlineDesktopWebViewController _desktopWebview =
      InlineDesktopWebViewController();
  bool _finished = false;
  bool _loading = true;
  String? _error;

  /// Callback captured on desktop, waiting for the user's
  /// Confirm tap. The button stays opaque/disabled while this
  /// is null — the visible detection monitor Okami asked for —
  /// and lights when a real callback arrives. Nothing is
  /// exchanged or saved before Confirm.
  Uri? _pendingCallback;

  @override
  void initState() {
    super.initState();
    if (philomenaDesktopWebView) {
      oauthDesktopCallback.value = null;
      oauthDesktopCallback.addListener(_onDesktopCallback);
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
    // §1146: name the capture without values, so the exported
    // log proves the callback arrived even when the engine
    // paints its own non-HTTP(S) redirect error page.
    Logger('OAuthCallback').info(
      'OAuthCallback leg provider=${uri.path} outcome=captured '
      'hasCode=${uri.queryParameters['code']?.isNotEmpty == true} '
      'hasError=${uri.queryParameters.containsKey('error')}',
    );
    if (mounted) {
      setState(() {
        _pendingCallback = uri;
        _loading = false;
        _error = null;
      });
    } else {
      _pendingCallback = uri;
    }
  }

  @override
  void dispose() {
    oauthDesktopCallback.removeListener(_onDesktopCallback);
    _desktopWebview.dispose();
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

  bool _allowDesktopNavigation(Uri uri) {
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
          'That link cannot open inside the sign-in page. '
          'Finish signing in here, or close this page and '
          'try again.',
        );
        return false;
      }(),
    };
  }

  /// Reloads the authorize page in the same inline WebView
  /// (the provider login landed on its home/Explore page
  /// instead of returning — now signed in there, a second
  /// authorize pass reaches consent/callback).
  Future<void> _retryDesktopAuthorize() async {
    if (_finished || _pendingCallback != null) return;
    try {
      await _desktopWebview.launch(widget.authorizeUri.toString());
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
    _desktopWebview.dispose();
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
              // §1146 (Okami 2026-12-28 12:24 CST, DeviantArt
              // PC): the engine paints its own white
              // "Redirection to URL with a scheme that is not
              // HTTP(S)" error page for the fluffyhoof://
              // callback even though it was captured and
              // Confirm lit — and confirming then reported
              // cancelled. Once captured, the WebView leaves
              // the tree entirely: no error page, and the
              // native texture can no longer swallow or
              // misroute the Confirm tap.
              child: _pendingCallback != null
                  ? const OAuthCallbackCapturedPanel()
                  : desktop
                  ? InlineDesktopWebView(
                      initialUrl: widget.authorizeUri.toString(),
                      controller: _desktopWebview,
                      shouldAllowNavigation: _allowDesktopNavigation,
                      onCreated: () {
                        if (mounted && !_finished) {
                          setState(() => _loading = false);
                        }
                      },
                      onLoadError: (url, message) {
                        final Uri? uri = Uri.tryParse(url);
                        if (uri != null && widget.isCallback(uri)) {
                          _captureCallback(uri);
                          return;
                        }
                        _showError(
                          'The sign-in page could not load '
                          '($message). Check the connection and '
                          'try again, or close this page.',
                        );
                      },
                    )
                  : WebViewWidget(
                      controller: _controller ??= _createController(),
                    ),
            ),
            if (desktop && widget.manualConfirm)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _pendingCallback == null
                            ? () => unawaited(_retryDesktopAuthorize())
                            : null,
                        child: Text(context.tr('Retry sign-in page')),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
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

/// §1146: shown instead of the WebView once the provider
/// callback is captured, so the engine's non-HTTP(S) redirect
/// error page never paints and Confirm is the only next step.
/// Nothing is exchanged or saved until that tap.
class OAuthCallbackCapturedPanel extends StatelessWidget {
  const OAuthCallbackCapturedPanel({super.key});

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.check_circle_outline, size: 48),
          const SizedBox(height: 16),
          Text(
            context.tr(
              'Sign-in returned to FluffyHoofs. '
              'Tap Confirm session below to save it.',
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    ),
  );
}
