import 'dart:async';
import 'dart:io';

import 'package:desktop_webview_window/desktop_webview_window.dart'
    show WebviewCookie;
import 'package:flutter/material.dart';
import 'package:telosnex_inappwebview/telosnex_inappwebview.dart' as inline;

/// §1074: the sign-in WebView lives inside FluffyHoofs on
/// desktop too. Windows uses WebView2 and Linux the bundled
/// WPE WebKit texture; neither opens a second native window.
/// This adapter is deliberately only the surface: each caller
/// keeps its existing session proof and manual Confirm tap.
class InlineDesktopWebViewController {
  inline.InAppWebViewController? _controller;
  String? _url;
  bool _disposed = false;

  String? get url => _url;
  bool get isReady => _controller != null && !_disposed;

  void _attach(inline.InAppWebViewController controller, String? url) {
    _controller = controller;
    _url = url;
  }

  void _setUrl(String? url) {
    if (url != null && url.isNotEmpty) _url = url;
  }

  Future<Object?> evaluateJavaScript(String source) async {
    final inline.InAppWebViewController? controller = _controller;
    if (controller == null || _disposed) return null;
    return controller.evaluateJavascript(source: source);
  }

  Future<void> launch(String url) async {
    final inline.InAppWebViewController? controller = _controller;
    if (controller == null || _disposed) return;
    _url = url;
    await controller.loadUrl(
      urlRequest: inline.URLRequest(url: inline.WebUri(url)),
    );
  }

  Future<void> reload() async {
    final inline.InAppWebViewController? controller = _controller;
    if (controller == null || _disposed) return;
    await controller.reload();
  }

  /// Cookies for [urls], plus the current page. Linux can read
  /// the whole jar; Windows reads each URL through this
  /// controller so partitioned/session cookies are included.
  /// The returned shape is the existing desktop capture shape,
  /// preserving its host/domain selection rules unchanged.
  Future<List<WebviewCookie>> cookiesFor(Iterable<String> urls) async {
    if (_disposed) return const [];
    final inline.CookieManager manager = inline.CookieManager.instance();
    final Map<String, WebviewCookie> found = {};
    void add(inline.Cookie cookie, String fallbackDomain) {
      final String domain = (cookie.domain ?? fallbackDomain).trim();
      final String path = (cookie.path ?? '/').trim();
      final String key = '$domain\n$path\n${cookie.name}';
      found[key] = WebviewCookie(
        name: cookie.name,
        value: cookie.value?.toString() ?? '',
        domain: domain,
        path: path.isEmpty ? '/' : path,
        expires: cookie.expiresDate == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(cookie.expiresDate!),
        secure: cookie.isSecure ?? false,
        httpOnly: cookie.isHttpOnly ?? false,
        sessionOnly: cookie.isSessionOnly ?? cookie.expiresDate == null,
      );
    }

    if (Platform.isLinux) {
      try {
        for (final inline.Cookie cookie in await manager.getAllCookies()) {
          add(cookie, Uri.tryParse(_url ?? '')?.host ?? '');
        }
      } on Object {
        // Per-URL reads below remain as the fallback.
      }
    }
    final Set<String> targets = {
      ...urls.where((url) => url.trim().isNotEmpty),
      ?_url,
    };
    for (final String target in targets) {
      final Uri? uri = Uri.tryParse(target);
      if (uri == null || uri.host.isEmpty) continue;
      try {
        final List<inline.Cookie> cookies = await manager.getCookies(
          url: inline.WebUri(target),
          webViewController: _controller,
        );
        for (final inline.Cookie cookie in cookies) {
          add(cookie, uri.host);
        }
      } on Object {
        // One origin failing must not lose another origin's
        // session (Pixiv family / Streaming extra origins).
      }
    }
    return found.values.toList();
  }

  void dispose() {
    _disposed = true;
    _controller = null;
  }
}

class InlineDesktopWebView extends StatefulWidget {
  const InlineDesktopWebView({
    super.key,
    required this.initialUrl,
    required this.controller,
    required this.shouldAllowNavigation,
    this.onCreated,
    this.onLoadError,
  });

  final String initialUrl;
  final InlineDesktopWebViewController controller;
  final bool Function(Uri uri) shouldAllowNavigation;
  final VoidCallback? onCreated;
  final void Function(String url, String message)? onLoadError;

  @override
  State<InlineDesktopWebView> createState() => _InlineDesktopWebViewState();
}

class _InlineDesktopWebViewState extends State<InlineDesktopWebView> {
  @override
  Widget build(BuildContext context) {
    return inline.InAppWebView(
      initialUrlRequest: inline.URLRequest(
        url: inline.WebUri(widget.initialUrl),
      ),
      initialSettings: inline.InAppWebViewSettings(
        useShouldOverrideUrlLoading: true,
      ),
      onWebViewCreated: (controller) {
        widget.controller._attach(controller, widget.initialUrl);
        widget.onCreated?.call();
      },
      shouldOverrideUrlLoading: (controller, action) async {
        final Uri? uri = action.request.url;
        if (uri == null) return inline.NavigationActionPolicy.CANCEL;
        widget.controller._setUrl(uri.toString());
        return widget.shouldAllowNavigation(uri)
            ? inline.NavigationActionPolicy.ALLOW
            : inline.NavigationActionPolicy.CANCEL;
      },
      onLoadStart: (controller, url) {
        widget.controller._setUrl(url?.toString());
      },
      onLoadStop: (controller, url) {
        widget.controller._setUrl(url?.toString());
      },
      onUpdateVisitedHistory: (controller, url, isReload) {
        widget.controller._setUrl(url?.toString());
      },
      onReceivedError: (controller, request, error) {
        if (request.isForMainFrame != true) return;
        widget.onLoadError?.call(request.url.toString(), error.description);
      },
      onCreateWindow: (controller, action) async {
        // Provider/pop-up flows stay in this same inline
        // surface instead of spawning a native window.
        final Uri? uri = action.request.url;
        if (uri == null || !widget.shouldAllowNavigation(uri)) {
          return false;
        }
        await widget.controller.launch(uri.toString());
        return true;
      },
    );
  }
}

/// §1074 wiring guard used by tests: desktop sign-in surfaces
/// must name the inline surface, never the native-window one.
bool desktopSignInUsesInlineWebView(String source) =>
    source.contains('InlineDesktopWebView') &&
    !source.contains('WebviewWindow.create');
