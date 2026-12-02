import 'dart:async';
import 'dart:io';

import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:e1547/account/account.dart';
import 'package:e1547/account/widget/cookie.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// The desktop page that captures a Philomena website session — the
/// desktop twin of [philomenaWebSessionCapturePage] (mobile).
///
/// `webview_flutter` has no Windows or Linux implementation, so the
/// mobile capture page cannot exist on desktop. This page opens the
/// sign-in form in a separate native browser window
/// (`desktop_webview_window`: WebView2 on Windows, WebKitGTK on
/// Linux) instead: the user signs in there for real — the only way
/// past the site's bot checks and the hCaptcha on the login form —
/// and the app reads the window's cookies and saves them into the
/// active identity's headers, next to the API key, exactly like the
/// mobile capture does.
///
/// Saving happens in two ways: tapping Save (which reads the
/// cookies fresh first), or just closing the browser window (the
/// page saves the last polled cookies and closes itself). Either
/// way, closing without signing in saves nothing and the account
/// still works — the session can be connected later from Edit
/// account.
class PhilomenaDesktopSessionCapturePage extends StatefulWidget {
  const PhilomenaDesktopSessionCapturePage({super.key, required this.identity});

  final Identity identity;

  @override
  State<PhilomenaDesktopSessionCapturePage> createState() =>
      _PhilomenaDesktopSessionCapturePageState();
}

class _PhilomenaDesktopSessionCapturePageState
    extends State<PhilomenaDesktopSessionCapturePage> {
  Webview? _webview;
  Timer? _poll;
  bool _creating = true;
  bool _saving = false;
  bool _done = false;
  String? _error;
  Map<String, String> _cookies = {};
  String? _userAgent;

  String get _host => linkToDisplay(widget.identity.host);

  String get _signInUrl =>
      '${normalizeHostUrl(widget.identity.host)}/sessions/new';

  bool get _signedIn => philomenaSessionCookieNames.any(_cookies.containsKey);

  @override
  void initState() {
    super.initState();
    unawaited(_openBrowser());
  }

  Future<void> _openBrowser() async {
    try {
      // On Windows this checks the WebView2 runtime is installed;
      // on Linux it always returns true.
      if (!await WebviewWindow.isWebviewAvailable()) {
        if (!mounted) return;
        setState(() {
          _creating = false;
          _error =
              'The WebView2 runtime is not installed on this computer, '
              'so the sign-in window cannot open. Install "Microsoft '
              'Edge WebView2 Runtime" from Microsoft and try again.';
        });
        return;
      }
      final Webview webview = await WebviewWindow.create(
        configuration: CreateConfiguration(
          title: 'Sign in on $_host',
          windows: WindowsWebviewOptions(
            userDataFolder: await philomenaDesktopWebView2UserDataFolder(),
          ),
        ),
      );
      _webview = webview;
      webview.onClose.then((_) {
        unawaited(_onBrowserClosed());
      });
      await webview.launch(_signInUrl);
      _poll = Timer.periodic(const Duration(seconds: 2), (_) {
        unawaited(_refreshCookies());
      });
      unawaited(_refreshCookies());
      if (!mounted) return;
      setState(() => _creating = false);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _creating = false;
        _error =
            'The sign-in window could not open ($e). On Linux this '
            'usually means WebKitGTK is missing: install '
            'libwebkit2gtk-4.1-0 for your distribution and try again.';
      });
    }
  }

  /// Reads the browser window's cookies (and the user agent, once)
  /// into the latest snapshot. The window shares its cookie store
  /// with the hidden website helper, so a session signed in here is
  /// the session the helper will use.
  Future<void> _refreshCookies() async {
    final Webview? webview = _webview;
    if (webview == null || _done) return;
    try {
      final String host = _normalizedHost(widget.identity.host);
      final List<WebviewCookie> all = await webview.getAllCookies();
      final Map<String, String> cookies = {
        for (final WebviewCookie cookie in all)
          if (_cookieBelongsToHost(cookie.domain, host))
            cookie.name: cookie.value,
      };
      String? agent = _userAgent;
      agent ??= await _readUserAgent(webview);
      if (!mounted) return;
      final bool changed =
          agent != _userAgent || !_mapsEqual(cookies, _cookies);
      if (changed) {
        setState(() {
          _cookies = cookies;
          _userAgent = agent;
        });
      }
    } on Object catch (_) {
      // The window closed between calls; its onClose handler deals
      // with that. Anything else is a transient read failure: the
      // next poll retries.
    }
  }

  Future<String?> _readUserAgent(Webview webview) async {
    try {
      final Object? result = await webview.evaluateJavaScript(
        'navigator.userAgent',
      );
      final String? agent = result is String ? result.trim() : null;
      return agent == null || agent.isEmpty ? null : agent;
    } on Object catch (_) {
      return null;
    }
  }

  Future<void> _save() async {
    if (_saving || _done) return;
    setState(() => _saving = true);
    await _refreshCookies();
    if (!mounted) return;
    if (!_signedIn) {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No website session found yet — sign in on the website '
            'first (tick "Remember me"), then tap Save.',
          ),
        ),
      );
      return;
    }
    final IdentityClient client = context.read<IdentityClient>();
    await savePhilomenaDesktopWebSession(
      client: client,
      identity: widget.identity,
      cookies: _cookies,
      userAgent: _userAgent,
    );
    _done = true;
    await _closeBrowser();
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  Future<void> _cancel() async {
    if (_done) return;
    _done = true;
    await _closeBrowser();
    if (!mounted) return;
    Navigator.of(context).pop(false);
  }

  /// The user closed the browser window directly: save the session
  /// if the last snapshot has one, then close this page too.
  Future<void> _onBrowserClosed() async {
    if (_done) return;
    _done = true;
    _poll?.cancel();
    _poll = null;
    _webview = null;
    // The page may already be gone (popped while the window was
    // closing): nothing left to save into or pop from.
    if (!mounted) return;
    if (!_signedIn) {
      Navigator.of(context).pop(false);
      return;
    }
    final IdentityClient client = context.read<IdentityClient>();
    await savePhilomenaDesktopWebSession(
      client: client,
      identity: widget.identity,
      cookies: _cookies,
      userAgent: _userAgent,
    );
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  Future<void> _closeBrowser() async {
    _poll?.cancel();
    _poll = null;
    final Webview? webview = _webview;
    _webview = null;
    if (webview != null) {
      try {
        await webview.close();
      } on Object catch (_) {
        // The window is already gone; nothing to close.
      }
    }
  }

  @override
  void dispose() {
    unawaited(_closeBrowser());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: const CloseButton(),
        title: Text('Sign in on $_host'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: _creating
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(_error!, style: Theme.of(context).textTheme.bodyMedium),
                  const SizedBox(height: 16),
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    child: const Text('Close'),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Sign in with your email and password in the '
                    'browser window that just opened (solve the bot '
                    'check if it appears) and tick "Remember me" so '
                    'the session lasts. Then tap Save below — or just '
                    'close the browser window, and the app saves the '
                    'session.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Icon(
                        _signedIn ? Icons.check_circle : Icons.warning_amber,
                        size: 18,
                        color: _signedIn
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).colorScheme.error,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          _signedIn
                              ? 'Signed in — tap Save to keep the session'
                              : 'Not signed in yet',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _saving ? null : _save,
                    child: Text(_saving ? 'Saving…' : 'Save session'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: _saving ? null : _cancel,
                    child: const Text('Cancel'),
                  ),
                ],
              ),
      ),
    );
  }
}

/// Saves cookies captured from a desktop browser window into the
/// identity's headers, next to the API key — mirroring
/// `CookieCapturePage.setCookies` (mobile): the captured cookies
/// merge into the stored `Cookie` header (stale Cloudflare cookies
/// stored as top-level headers are dropped, other headers such as
/// the API key are kept), and the browser user agent is stored when
/// one was read (Dio must present the same agent the bot check was
/// solved under). Returns whether a website session cookie was
/// saved.
Future<bool> savePhilomenaDesktopWebSession({
  required IdentityClient client,
  required Identity identity,
  required Map<String, String> cookies,
  String? userAgent,
}) async {
  final Map<String, String> headers = Map.of(identity.headers ?? {});
  final Set<String> captured = cookies.keys.toSet();
  headers.removeWhere(
    (key, value) => isCloudflareCookie(key) || captured.contains(key),
  );
  final Map<String, String> jar = parseCookieHeader(
    headers[HttpHeaders.cookieHeader],
  );
  jar.addAll(cookies);
  if (jar.isEmpty) return false;
  if (userAgent != null && userAgent.isNotEmpty) {
    headers[philomenaBrowserUserAgentHeader] = userAgent;
  }
  headers[HttpHeaders.cookieHeader] = jar.entries
      .map((entry) => '${entry.key}=${entry.value}')
      .join('; ');
  await client.replace(identity.copyWith(headers: headers));
  return philomenaSessionCookieNames.any(cookies.containsKey);
}

String _normalizedHost(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first;
  }
  if (name.startsWith('www.')) {
    name = name.substring(4);
  }
  return name;
}

bool _cookieBelongsToHost(String domain, String host) {
  final String name = domain.startsWith('.') ? domain.substring(1) : domain;
  return name == host || host.endsWith('.$name');
}

bool _mapsEqual(Map<String, String> a, Map<String, String> b) {
  if (a.length != b.length) return false;
  for (final MapEntry<String, String> entry in a.entries) {
    if (b[entry.key] != entry.value) return false;
  }
  return true;
}
