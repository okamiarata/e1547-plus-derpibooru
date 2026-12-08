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
}) => Navigator.of(context).push<Uri>(
  MaterialPageRoute(
    builder: (context) => OAuthWebViewPage(
      title: title,
      authorizeUri: authorizeUri,
      isCallback: isCallback,
    ),
  ),
);

class OAuthWebViewPage extends StatefulWidget {
  const OAuthWebViewPage({
    super.key,
    required this.title,
    required this.authorizeUri,
    required this.isCallback,
  });

  final String title;
  final Uri authorizeUri;
  final bool Function(Uri uri) isCallback;

  @override
  State<OAuthWebViewPage> createState() => _OAuthWebViewPageState();
}

class _OAuthWebViewPageState extends State<OAuthWebViewPage> {
  WebViewController? _controller;
  Webview? _desktopWebview;
  Timer? _desktopPoll;
  bool _finished = false;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (philomenaDesktopWebView) {
      unawaited(_openDesktopWebview());
    }
  }

  @override
  void dispose() {
    _desktopPoll?.cancel();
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
              _finish(uri);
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
              _finish(uri);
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
              _finish(uri);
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
          title: widget.title,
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
      webview.onClose.then((_) {
        // The user closed the native window: same as closing
        // this page — no callback, sign-in cancelled.
        if (!_finished) _finish(null);
      });
      await webview.launch(widget.authorizeUri.toString());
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
      _finish(uri);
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
      body: Column(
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
                    child: Text(
                      'Finish signing in in the window that just '
                      'opened. This page closes by itself when '
                      'the provider sends you back; closing it '
                      'first cancels the sign-in.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  )
                : WebViewWidget(
                    controller: _controller ??= _createController(),
                  ),
          ),
        ],
      ),
    );
  }
}
