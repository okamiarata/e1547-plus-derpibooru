import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:e1547/shared/data/philomena.dart'
    show philomenaDesktopWebView2UserDataFolder;
import 'package:e1547/logs/logs.dart' show Logger;
import 'package:flutter/material.dart';
import 'package:telosnex_inappwebview/telosnex_inappwebview.dart' as inline;
import 'package:webkit_webview_wayland_view/webkit_webview_wayland_view.dart'
    as wk;

/// §1074: the sign-in WebView lives inside FluffyHoofs on
/// desktop. Windows uses the inline WebView2 surface.
///
/// §1092: Linux must not load the inline plugin's bundled WPE
/// WebKit. The app already links WebKitGTK (the hidden session
/// legs), and a second JavaScriptCore in the process — its PAS
/// allocator interposing malloc — killed the AppImage at startup
/// on Okami's Bazzite PC (`pas panic: deallocation did fail`),
/// before any login opened. The Linux plugin is excluded from
/// the binary (tool/linux_drop_wpe_plugin.sh) and sign-in falls
/// back to the WebKitGTK window, the surface that worked before
/// §1074. The confirmer stays in the app page either way, opaque
/// until a real session, saved only on Okami's Confirm tap.
///
/// §1094 spike: Linux sign-in embedded in the app window on the
/// system WebKitGTK — the same engine as the hidden legs, so no
/// second JavaScriptCore — through a nested Wayland compositor
/// texture (webkit_webview_wayland_view, vendored under
/// third_party/ because upstream needs Dart ^3.14.2 and this
/// fork builds Dart 3.13). Each embedded page runs in its own
/// host process; if embedding is unavailable or the host fails
/// to start, sign-in falls back to the §1093 WebKitGTK window
/// with the confirmer still in the app. Windows keeps inline
/// WebView2. Nothing here is proven on Okami's Bazzite PC until
/// that verdict.
///
/// This adapter is deliberately only the surface: each caller
/// keeps its existing session proof and manual Confirm tap.
bool get inlineDesktopWebViewSupported =>
    !Platform.isLinux || wk.WebkitWindow.isEmbeddingAvailable;

class InlineDesktopWebViewController {
  inline.InAppWebViewController? _controller;
  Webview? _window;
  wk.WebkitWaylandController? _embedded;
  String? _url;
  bool _disposed = false;

  String? get url => _url;
  bool get isReady =>
      (_controller != null || _window != null || _embedded != null) &&
      !_disposed;

  void _attach(inline.InAppWebViewController controller, String? url) {
    _controller = controller;
    _url = url;
  }

  void _attachEmbedded(wk.WebkitWaylandController embedded, String? url) {
    _embedded = embedded;
    _url = url;
  }

  void _attachWindow(Webview window, String? url) {
    _window = window;
    _url = url;
  }

  void _setUrl(String? url) {
    if (url != null && url.isNotEmpty) _url = url;
  }

  Future<Object?> evaluateJavaScript(String source) async {
    if (_disposed) return null;
    final wk.WebkitWaylandController? embedded = _embedded;
    if (embedded != null) return embedded.evaluateJavaScript(source);
    final Webview? window = _window;
    if (window != null) return window.evaluateJavaScript(source);
    final inline.InAppWebViewController? controller = _controller;
    if (controller == null) return null;
    return controller.evaluateJavascript(source: source);
  }

  Future<void> launch(String url) async {
    if (_disposed) return;
    _url = url;
    final wk.WebkitWaylandController? embedded = _embedded;
    if (embedded != null) {
      embedded.launch(url);
      return;
    }
    final Webview? window = _window;
    if (window != null) {
      await window.launch(url);
      return;
    }
    final inline.InAppWebViewController? controller = _controller;
    if (controller == null) return;
    await controller.loadUrl(
      urlRequest: inline.URLRequest(url: inline.WebUri(url)),
    );
  }

  Future<void> reload() async {
    if (_disposed) return;
    final wk.WebkitWaylandController? embedded = _embedded;
    if (embedded != null) {
      await embedded.reload();
      return;
    }
    final Webview? window = _window;
    if (window != null) {
      await window.reload();
      return;
    }
    await _controller?.reload();
  }

  /// Cookies for [urls], plus the current page. The Linux
  /// fallback window reads its whole WebKitGTK jar; Windows
  /// reads each URL through the inline controller so
  /// partitioned/session cookies are included. The returned
  /// shape is the existing desktop capture shape, preserving
  /// its host/domain selection rules unchanged.
  Future<List<WebviewCookie>> cookiesFor(Iterable<String> urls) async {
    if (_disposed) return const [];
    final wk.WebkitWaylandController? embedded = _embedded;
    if (embedded != null) {
      try {
        final List<wk.WebkitCookie> cookies = await embedded.getAllCookies();
        return [
          for (final wk.WebkitCookie cookie in cookies)
            WebviewCookie(
              name: cookie.name,
              value: cookie.value,
              domain: cookie.domain,
              path: cookie.path,
              expires: cookie.expires,
              secure: cookie.secure,
              httpOnly: cookie.httpOnly,
              sessionOnly: cookie.sessionOnly,
            ),
        ];
      } on Object {
        return const [];
      }
    }
    final Webview? window = _window;
    if (window != null) {
      try {
        return await window.getAllCookies();
      } on Object {
        return const [];
      }
    }
    if (Platform.isLinux) {
      // No embedded page or window yet: never touch the WPE
      // inline plugin on Linux, it is not in the binary (§1092).
      return const [];
    }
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

  /// §1158: seeds the stored website session into this
  /// attempt's jar before the sign-in page loads, so
  /// Reconnect opens signed in instead of on Log In
  /// (Okami 2026-12-29 13:48 CST). Returns whether the
  /// surface accepted the seed; the Linux fallback window
  /// has no cookie-seeding API and answers false honestly.
  /// Values never log.
  Future<bool> seedCookies(List<WebviewCookie> cookies) async {
    if (_disposed || cookies.isEmpty) return false;
    final wk.WebkitWaylandController? embedded = _embedded;
    if (embedded != null) {
      try {
        await embedded.setCookies([
          for (final WebviewCookie c in cookies)
            wk.WebkitCookie(
              name: c.name,
              value: c.value,
              domain: c.domain,
              path: c.path,
              expires: c.expires,
              secure: c.secure,
              httpOnly: c.httpOnly,
              sessionOnly: c.sessionOnly,
            ),
        ]);
        return true;
      } on Object {
        return false;
      }
    }
    if (_window != null || Platform.isLinux) return false;
    try {
      final inline.CookieManager manager = inline.CookieManager.instance();
      for (final WebviewCookie c in cookies) {
        await manager.setCookie(
          url: inline.WebUri(
            'https://${c.domain.replaceFirst(RegExp(r'^\.'), '')}/',
          ),
          name: c.name,
          value: c.value,
          domain: c.domain,
          path: c.path,
          isSecure: c.secure,
          isHttpOnly: c.httpOnly,
          webViewController: _controller,
        );
      }
      return true;
    } on Object {
      return false;
    }
  }

  void dispose() {
    _disposed = true;
    _controller = null;
    final wk.WebkitWaylandController? embedded = _embedded;
    _embedded = null;
    if (embedded != null) {
      unawaited(embedded.dispose().then((_) {}, onError: (Object _) {}));
    }
    final Webview? window = _window;
    _window = null;
    if (window != null) {
      unawaited(window.close().then((_) {}, onError: (Object _) {}));
    }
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
    this.initialCookies = const [],
  });

  final String initialUrl;
  final InlineDesktopWebViewController controller;
  final bool Function(Uri uri) shouldAllowNavigation;
  final VoidCallback? onCreated;
  final void Function(String url, String message)? onLoadError;

  /// §1158: stored session seeded before first load.
  final List<WebviewCookie> initialCookies;

  @override
  State<InlineDesktopWebView> createState() => _InlineDesktopWebViewState();
}

class _InlineDesktopWebViewState extends State<InlineDesktopWebView> {
  Webview? _window;
  wk.WebkitWaylandController? _embedded;
  // §1182: one shared persistent WebView2 profile (the same
  // folder the desktop helper windows use), so a Google
  // account signed in once is offered again, like Android's
  // app-wide jar. Without an explicit environment the inline
  // surface used WebView2's default profile next to the
  // executable, which an installed app may not even write.
  static Future<inline.WebViewEnvironment?>? _windowsEnvironment;
  inline.WebViewEnvironment? _environment;
  bool _environmentReady = !Platform.isWindows;
  StreamSubscription<WebviewLoadError>? _errors;
  String? _failure;

  // §1109: refused-navigation verification (see _openLinux).
  Timer? _refusedCheck;
  final Set<String> _refusedHostsLogged = {};
  // §1334 log amendment: consecutive hijack recoveries
  // per refused host (see _verifyRefusedNavigation).
  final Map<String, int> _hijackRecoveries = {};

  @override
  void initState() {
    super.initState();
    if (Platform.isLinux) unawaited(_openLinux());
    if (Platform.isWindows) unawaited(_openWindowsEnvironment());
  }

  Future<void> _openWindowsEnvironment() async {
    _windowsEnvironment ??= () async {
      try {
        return await inline.WebViewEnvironment.create(
          settings: inline.WebViewEnvironmentSettings(
            userDataFolder: await philomenaDesktopWebView2UserDataFolder(),
          ),
        );
      } on Object {
        return null; // Default profile still signs in.
      }
    }();
    _environment = await _windowsEnvironment;
    if (mounted) setState(() => _environmentReady = true);
  }

  /// §1095: Linux sign-in opens embedded in the app window
  /// first (§1094). The external WebKitGTK window is only the
  /// fallback when embedding is unavailable or its host process
  /// fails — §1094 shipped the controller plumbing but initState
  /// still opened the fallback window unconditionally, so Okami
  /// got an external window with the Confirm bar hidden behind
  /// it in the app.
  Future<void> _openLinux() async {
    if (!wk.WebkitWindow.isEmbeddingAvailable) {
      await _openFallbackWindow();
      return;
    }
    try {
      final wk.WebkitWaylandController embedded =
          await wk.WebkitWaylandController.create(
            configuration: const wk.WebkitConfiguration(
              title: 'FluffyHoofs sign-in',
              windowWidth: 1100,
              windowHeight: 800,
            ),
          );
      if (!mounted) {
        await embedded.dispose();
        return;
      }
      _embedded = embedded;
      widget.controller._attachEmbedded(embedded, widget.initialUrl);
      String lastAllowed = widget.initialUrl;
      embedded.setOnUrlRequestCallback((String url) {
        final Uri? uri = Uri.tryParse(url);
        if (uri == null) return false;
        if (!widget.shouldAllowNavigation(uri)) {
          // §1109 (Okami 2026-12-27 02:33 CST: embedded
          // nhentai sign-in went white after logging in
          // and Confirm never lit): the plugin reports
          // EVERY frame's navigation (decide-policy has
          // no main-frame flag), so an ad/captcha iframe
          // on a foreign host was treated as a popup
          // hijack: stop() killed the main load and
          // launch(lastAllowed) restarted it, the fresh
          // page loaded the same iframe, and the loop
          // left a blank white page whose session proof
          // never saw the signed-in nav. The guard is
          // main-frame only (§703), so a refused report
          // is verified against the page's real
          // location.href first: still on an allowed
          // host means subframe — ignore it and let the
          // sign-in finish; actually landed on the
          // refused host means hijack — return to the
          // last allowed page. OAuth callback capture
          // stays synchronous in the caller.
          _verifyRefusedNavigation(embedded, uri, () => lastAllowed);
          return false;
        }
        lastAllowed = url;
        widget.controller._setUrl(url);
        return true;
      });
      embedded.setOnWebProcessTerminatedCallback((reason) {
        if (!mounted || _embedded != embedded) return;
        _embedded = null;
        widget.controller._embedded = null;
        // §1109: repaint now, or the dead embedded
        // texture stays as a blank white page while the
        // fallback window opens (or if it fails).
        setState(() {});
        unawaited(embedded.dispose());
        unawaited(_openFallbackWindow());
      });
      await widget.controller.seedCookies(widget.initialCookies);
      embedded.launch(widget.initialUrl);
      widget.onCreated?.call();
      if (mounted) setState(() {});
    } on Object {
      if (mounted) await _openFallbackWindow();
    }
  }

  /// §1109: a refused navigation report from the embedded
  /// page is only a hijack if the main frame really landed
  /// there. Subframe reports (ads, captcha, analytics) are
  /// ignored so the sign-in load is never stopped; a real
  /// main-frame landing on a refused host returns to the
  /// last allowed page. Debounced: a burst of iframe
  /// reports verifies once, against the latest.
  void _verifyRefusedNavigation(
    wk.WebkitWaylandController embedded,
    Uri refused,
    String Function() lastAllowed,
  ) {
    // §1146: a refused non-HTTP(S) scheme (the OAuth
    // fluffyhoof:// callback) can never be a main-frame
    // hijack the engine landed on — verifying it could read
    // location.href as that scheme and relaunch the last
    // allowed page (the authorize page) over a captured
    // callback. Only web navigations need the §1109 check.
    if (!refusedNavigationNeedsVerify(refused)) return;
    // §1333 (Okami 2026-12-31 19:25 CST, PC build
    // §1310–§1321: nhentai capture landed on an
    // AliExpress 404, «Not signed in yet»): cancelling
    // and re-arming on every refused report starved
    // the check — ad iframes report in a steady burst,
    // so the 1.2 s timer never fired and the hijacked
    // main frame stayed on the ad host, where no
    // session could ever be proved or saved. The
    // check reads the real location.href, so the
    // first armed timer already judges every report
    // in the burst; later ones must not postpone it.
    if (_refusedCheck?.isActive ?? false) return;
    _refusedCheck = Timer(const Duration(milliseconds: 1200), () async {
      if (!mounted || _embedded != embedded) return;
      String? href;
      try {
        final String? raw = await embedded.evaluateJavaScript('location.href');
        // The embedded bridge JSON-encodes string results.
        href = raw == null ? null : _decodeEmbeddedString(raw);
      } on Object {
        href = null;
      }
      if (!mounted || _embedded != embedded) return;
      final Uri? current = Uri.tryParse(href ?? '');
      if (current == null || current.host.isEmpty) return;
      // §1146: never relaunch over a captured non-HTTP(S)
      // callback the page reports as its location.
      if (!refusedNavigationNeedsVerify(current)) return;
      if (widget.shouldAllowNavigation(current)) {
        // Subframe report: the sign-in page itself is
        // fine. Keep the controller URL honest too.
        widget.controller._setUrl(current.toString());
        if (_refusedHostsLogged.add(refused.host)) {
          Logger('SessionDetect').info(
            'SessionDetect leg host=${refused.host} '
            'outcome=subframe-ignored',
          );
        }
        return;
      }
      // §1334 log amendment (Okami 2026-12-31 19:31
      // CST): hijack-recovered fired five-plus times
      // in a row — relaunching the last allowed page
      // (the ad-carrying home) re-hijacked instantly,
      // cookies read empty while waiting, and no
      // session could settle. After two recoveries
      // to the same host, return to the sign-in page
      // itself instead of the page that keeps
      // bouncing. The count is per capture: clearing
      // it on the recovery relaunch itself (an allowed
      // navigation) would restart the loop forever.
      final int recoveries = (_hijackRecoveries[current.host] ?? 0) + 1;
      _hijackRecoveries[current.host] = recoveries;
      Logger('SessionDetect').info(
        'SessionDetect leg host=${current.host} '
        'outcome=hijack-recovered recoveries=$recoveries',
      );
      embedded.launch(
        recoveries >= 3 ? widget.initialUrl : lastAllowed(),
      );
    });
  }

  static String? _decodeEmbeddedString(String raw) {
    final String value = raw.trim();
    if (value.length >= 2 && value.startsWith('"') && value.endsWith('"')) {
      try {
        final Object? decoded = jsonDecode(value);
        if (decoded is String) return decoded;
      } on FormatException {
        // Fall through: use the raw value.
      }
    }
    return value.isEmpty ? null : value;
  }

  /// §1092 Linux fallback: the sign-in page opens in the
  /// WebKitGTK window; this page keeps the confirmer and the
  /// session proof, exactly as the inline surface does.
  Future<void> _openFallbackWindow() async {
    try {
      final Webview window = await WebviewWindow.create(
        configuration: const CreateConfiguration(
          title: 'FluffyHoofs sign-in',
          windowWidth: 900,
          windowHeight: 650,
        ),
      );
      if (!mounted) {
        await window.close();
        return;
      }
      _window = window;
      widget.controller._attachWindow(window, widget.initialUrl);
      await window.setOnUrlRequestCallback((String url) {
        final Uri? uri = Uri.tryParse(url);
        if (uri == null) return false;
        widget.controller._setUrl(url);
        return widget.shouldAllowNavigation(uri);
      });
      window.navigationState.addListener(() {
        widget.controller._setUrl(window.navigationState.value.url);
      });
      _errors = window.onLoadError.listen((WebviewLoadError error) {
        widget.onLoadError?.call(error.url, error.description);
      });
      await window.launch(widget.initialUrl);
      widget.onCreated?.call();
      if (mounted) setState(() {});
    } on Object catch (e) {
      if (mounted) setState(() => _failure = '$e');
      widget.onLoadError?.call(widget.initialUrl, '$e');
    }
  }

  @override
  void dispose() {
    _refusedCheck?.cancel();
    unawaited(_errors?.cancel());
    final wk.WebkitWaylandController? embedded = _embedded;
    _embedded = null;
    if (embedded != null) {
      unawaited(embedded.dispose().then((_) {}, onError: (Object _) {}));
    }
    final Webview? window = _window;
    _window = null;
    if (window != null) {
      unawaited(window.close().then((_) {}, onError: (Object _) {}));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (Platform.isLinux) {
      final wk.WebkitWaylandController? embedded = _embedded;
      if (embedded != null) {
        return wk.WebkitWaylandView(controller: embedded);
      }
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.open_in_browser, size: 40),
              const SizedBox(height: 16),
              Text(
                _failure ??
                    'The sign-in page opened in its own window. '
                        'Sign in there, then come back here: the '
                        'Confirm session button is below, in '
                        'FluffyHoofs, and lights up when the '
                        'session is detected.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _window == null
                    ? null
                    : () => unawaited(
                        widget.controller.launch(widget.initialUrl),
                      ),
                child: const Text('Reload sign-in page'),
              ),
            ],
          ),
        ),
      );
    }
    if (!_environmentReady) {
      return const Center(child: CircularProgressIndicator());
    }
    return inline.InAppWebView(
      webViewEnvironment: _environment,
      // §1166 amendment: with a seed, do not load the
      // sign-in page first and overwrite its session
      // cookie afterwards — a login form minted under the
      // pre-seed cookie dies as Invalid request (Inkbunny
      // token). Start blank, seed, then load once.
      initialUrlRequest: inline.URLRequest(
        url: inline.WebUri(
          widget.initialCookies.isEmpty ? widget.initialUrl : 'about:blank',
        ),
      ),
      initialSettings: inline.InAppWebViewSettings(
        useShouldOverrideUrlLoading: true,
        // §1182: never incognito — the profile above is the
        // persistent jar Google's account chooser reads.
        incognito: false,
      ),
      onWebViewCreated: (controller) async {
        widget.controller._attach(controller, widget.initialUrl);
        if (widget.initialCookies.isNotEmpty) {
          await widget.controller.seedCookies(widget.initialCookies);
          await widget.controller.launch(widget.initialUrl);
        }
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
/// (§1092: the Linux fallback lives inside the surface itself.)
bool desktopSignInUsesInlineWebView(String source) =>
    source.contains('InlineDesktopWebView') &&
    !source.contains('WebviewWindow.create');

/// §1146: only refused web navigations need the §1109
/// subframe/hijack verification. A refused app scheme (the
/// OAuth `fluffyhoof://` callback) is captured by the caller
/// synchronously and must never trigger a relaunch of the
/// last allowed page.
bool refusedNavigationNeedsVerify(Uri uri) =>
    uri.scheme == 'http' || uri.scheme == 'https';
