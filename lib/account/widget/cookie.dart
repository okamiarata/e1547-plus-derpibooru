import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:webview_cookie_manager_plus/webview_cookie_manager_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';

class CookieCapturePage extends StatefulWidget {
  const CookieCapturePage({
    super.key,
    this.title,
    this.initialUrl,
    this.captureAllCookies = false,
    this.useDefaultUserAgent = false,
    this.sessionCookieNames,
    this.instructions,
    this.captureUrls,
  });

  final Widget? title;

  /// URL the WebView opens. Defaults to the active host's root (the
  /// Cloudflare challenge flow).
  final String? initialUrl;

  /// When true, every cookie the WebView holds for the host is saved
  /// (used for Philomena website sessions, which need the session
  /// cookies plus whatever bot-check cookies the WebView solved).
  /// When false (the default), only Cloudflare cookies are saved.
  final bool captureAllCookies;

  /// When true, the WebView keeps its native default user agent
  /// (real Chrome on the device) instead of the app's agent. Used
  /// for Philomena website sessions: Anubis denies the app's agent
  /// on HTML pages outright, while a real browser agent gets the
  /// JavaScript challenge the WebView can solve. The agent is read
  /// back from the WebView and stored, so Dio presents the same one.
  final bool useDefaultUserAgent;

  /// Cookie names that prove a session exists (e.g. FurAffinity's
  /// `a` + `b`, or Philomena's session cookies). When set, the page
  /// auto-saves and closes the moment the WebView lands on a page
  /// that proves a login — the navigation is the login-success
  /// signal (like NOC, which harvests on landing on `/` or
  /// `/user/*`), and the cookies are the confirmation. On
  /// FurAffinity both `a` and `b` must be present (a lone `b` is
  /// the anonymous mint on the login form) AND the loaded page must
  /// name the logged-in user (see
  /// [furAffinityCaptureShouldAutoSave]): the jar still holds the
  /// old session on purpose, so cookie presence alone would save
  /// the stale session and close the sign-in on the login form or
  /// the challenge page itself. The redirect target after `/login/`
  /// still does not matter — any landing that names the user proves
  /// the login; other hosts keep the home/user-page landing check.
  /// When null (the generic Cloudflare-only page), only the manual
  /// ✓ button saves.
  final Set<String>? sessionCookieNames;

  /// Optional explanation shown above the WebView.
  final Widget? instructions;

  /// Cookie-harvest URLs overriding the identity host's (the
  /// Nitter challenge resolver captures an instance's cookies,
  /// not the Twitter identity host's).
  final List<String>? captureUrls;

  @override
  State<CookieCapturePage> createState() => _CookieCapturePageState();
}

class _CookieCapturePageState extends State<CookieCapturePage> {
  late final Logger logger = Logger('CookieCapture', {
    'host': context.read<Client>().host,
  });

  late final WebViewController controller = _createController();

  // Whether the navigation-triggered auto-save already ran, so a
  // second page finish cannot save (and pop) twice.
  bool _autoSaved = false;

  // Reddit: whether the capture already detoured to
  // old.reddit.com to mint `reddit_session` (see
  // [redditCaptureNeedsOldReddit]). Once only — if old Reddit
  // still does not mint it, the manual check stays the fallback.
  bool _redditOldRedirected = false;

  // Built lazily on first use in build(): Theme.of() (an inherited
  // widget lookup) is not allowed in initState(), and this keeps the
  // controller creation exactly where the original code had it.
  WebViewController _createController() {
    final WebViewController controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Theme.of(context).colorScheme.surface)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (String url) => unawaited(_maybeAutoSave(url)),
        ),
      );
    if (!widget.useDefaultUserAgent) {
      controller.setUserAgent(AppInfo.instance.userAgent);
    }
    // The stale Cloudflare clearance is dropped before the sign-in
    // page loads (see [clearCloudflareCookiesForHost]); the page
    // itself loads once that is done, so the challenge it presents
    // is always fresh.
    unawaited(_clearThenLoad(controller));
    return controller;
  }

  Future<void> _clearThenLoad(WebViewController controller) async {
    await clearCloudflareCookiesForHost(
      context.read<IdentityClient>().identity.host,
    );
    if (!mounted) return;
    await controller.loadRequest(
      Uri.parse(
        widget.initialUrl ?? normalizeHostUrl(context.read<Client>().host),
      ),
    );
  }

  /// Reads every cookie the WebView holds for the capture host:
  /// the host itself, its `www.` variant (the login page lives
  /// there after the redirect, and cookies set host-only for it
  /// are invisible to a query for the bare host), and the WebView's
  /// current URL when it differs. Later entries win on name clash.
  Future<List<Cookie>> _readCaptureCookies() async {
    final IdentityClient client = context.read<IdentityClient>();
    final WebviewCookieManager cookieManager = WebviewCookieManager();
    String? currentUrl;
    try {
      currentUrl = (await controller.currentUrl())?.toString();
    } on Object catch (_) {
      currentUrl = null;
    }
    final List<Cookie> cookies = [];
    for (final String url
        in widget.captureUrls ??
            captureUrlsForHost(client.identity.host, currentUrl: currentUrl)) {
      try {
        cookies.addAll(await cookieManager.getCookies(url));
      } on Object catch (_) {
        // A failed read just skips this URL.
      }
    }
    return cookies;
  }

  /// The HTML of the page the capture WebView currently shows, or
  /// null when it cannot be read. `outerHTML` comes back
  /// JSON-encoded on Android (see [_decodeJavaScriptString]).
  Future<String?> _readCapturePageHtml() async {
    try {
      final Object result = await controller.runJavaScriptReturningResult(
        'document.documentElement.outerHTML',
      );
      final String? html = _decodeJavaScriptString(result);
      if (html == null || html.isEmpty) return null;
      return html;
    } on Object catch (e, stacktrace) {
      logger.warn('Failed to read capture page HTML', null, e, stacktrace);
      return null;
    }
  }

  /// Saves [cookies] into the active identity's headers (merging
  /// with the stored `Cookie` header) and reads back the WebView's
  /// browser user agent when capturing all cookies. Returns whether
  /// anything was saved.
  Future<bool> _saveCapture(BuildContext context, List<Cookie> cookies) async {
    IdentityClient client = context.read<IdentityClient>();
    Map<String, String> headers = Map.of(client.identity.headers ?? {});
    // Drop cookies the old logic wrongly stored as top-level headers.
    // (Only cookie names are dropped here — never other headers such
    // as the stored API key.)
    Set<String> captured = cookies.map((cookie) => cookie.name).toSet();
    headers.removeWhere(
      (key, value) => isCloudflareCookie(key) || captured.contains(key),
    );

    final String? merged = mergeCapturedCookies(
      existing: headers[HttpHeaders.cookieHeader],
      captured: cookies,
      captureAllCookies: widget.captureAllCookies,
    );
    if (merged == null) return false;

    if (widget.captureAllCookies) {
      // The WebView's real browser user agent: Dio must present the
      // same agent the Anubis challenge was solved under, or the
      // HTML calls are denied too. Read back from the page; failure
      // here is not fatal (the cookies are what matter most).
      try {
        final Object result = await controller.runJavaScriptReturningResult(
          'navigator.userAgent',
        );
        final String? agent = _decodeJavaScriptString(result);
        if (agent != null && agent.isNotEmpty) {
          headers[philomenaBrowserUserAgentHeader] = agent;
        }
      } on Exception catch (e, stacktrace) {
        logger.warn('Failed to read WebView user agent', null, e, stacktrace);
      }
    }

    headers[HttpHeaders.cookieHeader] = merged;
    client.replace(client.identity.copyWith(headers: headers));
    return true;
  }

  /// Saves the cookies the WebView currently holds into the
  /// active identity's headers. Returns whether anything was saved.
  Future<bool> setCookies(BuildContext context) async {
    final List<Cookie> cookies = await _readCaptureCookies();
    if (!context.mounted) return false;
    return _saveCapture(context, cookies);
  }

  /// Auto-saves when the WebView lands on a page that proves a
  /// login and holds the session cookies.
  ///
  /// FurAffinity needs BOTH `a` and `b` (a lone `b` is the
  /// anonymous mint on the login form — see
  /// [furAffinityCaptureHasSession]) AND the loaded page naming
  /// the logged-in user (see [furAffinityCaptureShouldAutoSave]).
  /// The cookies alone prove nothing about the page that just
  /// loaded — the jar keeps the old session on purpose (see
  /// [clearCloudflareCookiesForHost]) — so without the page proof
  /// the auto-save would fire on the login form and on the
  /// Cloudflare challenge page itself, saving the stale session
  /// and closing the sign-in before the user can type or the
  /// challenge can finish. The redirect target after `/login/`
  /// still does not matter: any landing that names the user proves
  /// the login, so no path check applies. Other hosts keep the
  /// home/user-page landing check — that navigation is the
  /// login-success signal there — with any session cookie present
  /// (their session names have no login-only member, so the path
  /// is what proves the login). The manual ✓ button stays as the
  /// fallback, and a page that cannot be read proves nothing and
  /// leaves the WebView open for it.
  Future<void> _maybeAutoSave(String url) async {
    final Set<String>? sessionNames = widget.sessionCookieNames;
    if (sessionNames == null || sessionNames.isEmpty) return;
    if (_autoSaved || !mounted) return;
    final Uri? uri = Uri.tryParse(url);
    if (uri == null) return;
    final bool isFurAffinity = isFurAffinityHost(context.read<Client>().host);
    final bool isPixiv = isPixivHost(context.read<Client>().host);
    final bool isReddit = isRedditHost(context.read<Client>().host);
    final String path = uri.path;
    if (!isFurAffinity &&
        !isPixiv &&
        !isReddit &&
        path != '/' &&
        !path.startsWith('/user/')) {
      return;
    }
    final List<Cookie> cookies = await _readCaptureCookies();
    if (!mounted || _autoSaved) return;
    final Set<String> present = cookies.map((cookie) => cookie.name).toSet();
    if (isFurAffinity) {
      // The jar still holds the old session on purpose (see
      // [clearCloudflareCookiesForHost]), so `a` + `b` being
      // present proves nothing about the page that just loaded:
      // the login form and the Cloudflare challenge page both
      // load with the old session in the jar. Only a page that
      // names the logged-in user proves a fresh login — on any
      // landing path, so the real post-login redirects
      // (`/msg/submissions/`, `/controls/`, ...) still auto-save.
      // Without that proof the WebView stays open: the user
      // finishes the sign-in (or the challenge finishes) and the
      // next page finish re-checks; the manual ✓ stays as the
      // fallback.
      final String? html = await _readCapturePageHtml();
      if (!mounted || _autoSaved) return;
      if (html == null ||
          !furAffinityCaptureShouldAutoSave(
            presentCookieNames: present,
            pageHtml: html,
          )) {
        return;
      }
    } else if (isPixiv) {
      // Same lesson as FurAffinity: PHPSESSID exists for guests
      // and the jar keeps the old session, so only a page naming
      // the signed-in user proves a fresh login.
      final String? html = await _readCapturePageHtml();
      if (!mounted || _autoSaved) return;
      if (html == null ||
          !pixivCaptureShouldAutoSave(
            presentCookieNames: present,
            pageHtml: html,
          )) {
        return;
      }
    } else if (isReddit) {
      // Same lesson again: the jar keeps the old
      // `reddit_session`, so the login form and the bot-check
      // page both load with it present. Only a page naming the
      // signed-in user (and neither login nor challenge) proves
      // a fresh login.
      final String? html = await _readCapturePageHtml();
      if (!mounted || _autoSaved) return;
      if (html == null) return;
      if (!_redditOldRedirected &&
          redditCaptureNeedsOldReddit(
            presentCookieNames: present,
            pageHtml: html,
            pageUrl: url,
          )) {
        // Signed in on the modern site, but only `token_v2` was
        // minted: old.reddit.com mints the `reddit_session`
        // cookie the JSON reads need, under the same login.
        _redditOldRedirected = true;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Finishing sign-in on old Reddit…')),
        );
        await controller.loadRequest(Uri.parse('https://old.reddit.com/'));
        return;
      }
      if (!redditCaptureShouldAutoSave(
        presentCookieNames: present,
        pageHtml: html,
        pageUrl: url,
      )) {
        return;
      }
    } else if (!sessionNames.any(present.contains)) {
      return;
    }
    _autoSaved = true;
    final bool saved = await _saveCapture(context, cookies);
    if (!mounted) return;
    if (saved) {
      // Visible confirmation: the page closes itself on
      // auto-save, so without this the user cannot tell a saved
      // session from a page they closed by accident.
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Website session saved')));
      await Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(leading: const CloseButton(), title: widget.title),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.instructions != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: widget.instructions!,
            ),
          Expanded(child: WebViewWidget(controller: controller)),
        ],
      ),
      floatingActionButtonLocation: Handedness.of(
        context,
      ).floatingActionButtonLocation,
      floatingActionButton: FloatingActionButton(
        child: const Icon(Icons.check),
        onPressed: () async {
          NavigatorState navigator = Navigator.of(context);
          // Reddit manual save with only `token_v2` would store a
          // session the JSON reads cannot use and still claim
          // success: detour to old Reddit to mint
          // `reddit_session` first, and stay open for auto-save.
          if (isRedditHost(context.read<Client>().host) &&
              !_redditOldRedirected) {
            final List<Cookie> cookies = await _readCaptureCookies();
            if (!context.mounted) return;
            final Set<String> present = cookies
                .map((cookie) => cookie.name)
                .toSet();
            if (!present.contains('reddit_session') &&
                present.contains('token_v2')) {
              _redditOldRedirected = true;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Finishing sign-in on old Reddit…'),
                ),
              );
              await controller.loadRequest(
                Uri.parse('https://old.reddit.com/'),
              );
              return;
            }
          }
          bool saved = false;
          try {
            saved = await setCookies(context);
          } on Exception catch (e, stacktrace) {
            logger.error('Failed to capture cookies', null, e, stacktrace);
          }
          if (saved && context.mounted) {
            // Visible confirmation, same as the auto-save: without
            // it the user cannot tell a saved session from a page
            // they closed by accident.
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  widget.sessionCookieNames == null
                      ? 'Cookies saved'
                      : 'Website session saved',
                ),
              ),
            );
          }
          await navigator.maybePop();
        },
      ),
    );
  }
}

/// Discards stored Cloudflare cookies once the host has rejected them.
///
/// Silent: this is a header-only rotation — a notified replace
/// would rebuild the whole `Client`, closing its Dio under any
/// pending load (see [IdentityClient.replaceSilently]).
Future<void> dropCloudflareCookies(IdentityClient client) async {
  Map<String, String>? headers = withoutCloudflareCookies(
    client.identity.headers,
  );
  if (headers == null) return;
  await client.replaceSilently(client.identity.copyWith(headers: headers));
}

/// Strips Cloudflare cookies from [headers], or null when nothing changes.
Map<String, String>? withoutCloudflareCookies(Map<String, String>? headers) {
  String? existing = headers?[HttpHeaders.cookieHeader];
  if (existing == null) return null;

  List<String> pairs = existing.split('; ');
  List<String> kept = pairs
      .where((pair) => !isCloudflareCookie(pair.split('=').first))
      .toList();
  if (kept.length == pairs.length) return null;

  Map<String, String> result = Map.of(headers!);
  if (kept.isEmpty) {
    result.remove(HttpHeaders.cookieHeader);
  } else {
    result[HttpHeaders.cookieHeader] = kept.join('; ');
  }
  return result;
}

bool isCloudflareCookie(String name) {
  // Challenge state cookies are transient and pointless to persist.
  if (name.startsWith('cf_chl')) return false;
  return name.startsWith('cf_') || name.startsWith('__cf');
}

/// URLs whose cookies the capture reads for [host]: the host
/// itself, its `www.` variant, and the WebView's current URL when
/// it differs.
///
/// The `www.` variant matters: the login page lives there after
/// the redirect, and cookies set host-only for it are invisible to
/// a query for the bare host — a capture that only asked the bare
/// host could sign in and still save nothing (or save the session
/// without its `cf_clearance`).
List<String> captureUrlsForHost(String host, {String? currentUrl}) {
  final String origin = normalizeHostUrl(host);
  final List<String> urls = [origin];
  if (isRedditHost(host)) {
    // The session is minted on www.reddit.com but read on
    // old.reddit.com; cookies set host-only for either one are
    // invisible to a query for the other, so harvest both.
    for (final String url in const [
      'https://www.reddit.com',
      'https://old.reddit.com',
    ]) {
      if (!urls.contains(url)) urls.add(url);
    }
  }
  final Uri? uri = Uri.tryParse(origin);
  if (!isRedditHost(host) &&
      uri != null &&
      uri.host.isNotEmpty &&
      !uri.host.startsWith('www.')) {
    final String www = '${uri.scheme}://www.${uri.host}';
    if (!urls.contains(www)) urls.add(www);
  }
  if (currentUrl != null) {
    final Uri? current = Uri.tryParse(currentUrl);
    if (current != null && current.host.isNotEmpty) {
      final String currentOrigin = current.origin;
      if (!urls.contains(currentOrigin)) urls.add(currentOrigin);
    }
  }
  return urls;
}

/// Merges WebView [captured] cookies into the stored `Cookie`
/// header value [existing].
///
/// Later entries win on name clash; the stored header's cookies
/// survive unless the WebView has a newer value for the name. When
/// [captureAllCookies] is false only Cloudflare cookies are kept;
/// when true every cookie is kept. Returns the new header value,
/// or null when nothing was captured and nothing was stored.
String? mergeCapturedCookies({
  required String? existing,
  required Iterable<Cookie> captured,
  required bool captureAllCookies,
}) {
  bool keep(String name) => captureAllCookies || isCloudflareCookie(name);
  final Map<String, String> jar = {};
  if (existing != null) {
    for (final String pair in existing.split('; ')) {
      final int split = pair.indexOf('=');
      if (split <= 0) continue;
      final String name = pair.substring(0, split);
      if (keep(name)) jar[name] = pair.substring(split + 1);
    }
  }
  for (final Cookie cookie in captured) {
    if (keep(cookie.name)) jar[cookie.name] = cookie.value;
  }
  if (jar.isEmpty) return null;
  return jar.entries.map((entry) => '${entry.key}=${entry.value}').join('; ');
}

/// Drops the stale Cloudflare transport cookies from the WebView's
/// jar for [host] (apex + `www.`), before the sign-in page loads:
/// a stale `cf_clearance` can make the login page challenge-loop,
/// and the fresh sign-in mints a new one anyway.
///
/// Session cookies are deliberately kept — unlike NOC's blanket
/// `removeAllCookies()`: when the WebView is still signed in, the
/// login page redirects straight to `/` or `/user/*` and the
/// capture's auto-save harvests the fresh clearance without the
/// user retyping a password. A failed clear never throws.
Future<void> clearCloudflareCookiesForHost(String host) async {
  final WebviewCookieManager cookieManager = WebviewCookieManager();
  for (final String url in captureUrlsForHost(host)) {
    try {
      final List<Cookie> cookies = await cookieManager.getCookies(url);
      final List<Cookie> stale = [];
      for (final Cookie cookie in cookies) {
        if (!isCloudflareCookie(cookie.name)) continue;
        try {
          stale.add(
            Cookie(cookie.name, cookie.value)
              ..domain = cookie.domain
              ..path = cookie.path ?? '/'
              ..expires = DateTime.fromMillisecondsSinceEpoch(0),
          );
        } on Object catch (_) {
          // An unserializable cookie just stays; the fresh
          // sign-in overwrites it.
        }
      }
      if (stale.isNotEmpty) {
        await cookieManager.setCookies(stale);
      }
    } on Object catch (_) {
      // A failed clear must never block the sign-in page.
    }
  }
}

/// Merges the Cloudflare transport cookies the (hidden) WebView
/// currently holds for a FurAffinity host ([live]) into the stored
/// `Cookie` header value [existing], returning the value to persist
/// — or `null` when nothing persistable changed.
///
/// Only a `cf_clearance` change persists: `__cf_bm` rotates
/// constantly, and persisting it would rebuild the whole client on
/// every page (the same exclusion as the Dio fold, see
/// `_furAffinitySessionCookiesChanged` in `client/data/dio.dart`).
/// A fresh `__cf_bm` is still folded into the returned value when
/// the clearance persists alongside it, and the Dio fold carries
/// the fresh one in memory on every response either way — so a
/// `__cf_bm`-only rotation never triggers a persist on its own.
String? mergeFurAffinityWebViewCookies({
  required String? existing,
  required Map<String, String> live,
}) {
  final Map<String, String> jar = parseCookieHeader(existing);
  bool clearanceChanged = false;
  for (final MapEntry<String, String> entry in live.entries) {
    if (jar[entry.key] != entry.value) {
      jar[entry.key] = entry.value;
      if (entry.key == 'cf_clearance') clearanceChanged = true;
    }
  }
  if (!clearanceChanged) return null;
  return jar.entries.map((entry) => '${entry.key}=${entry.value}').join('; ');
}

/// Copies the Cloudflare transport cookies the (hidden) WebView
/// currently holds for a FurAffinity host into the stored identity
/// headers, so Dio's frozen copy of `cf_clearance` follows the live
/// browser session instead of going stale on its own.
///
/// Only transport cookies are copied, never `a` + `b`: the
/// clearance is bound to the browser that solved it, not to the
/// account, so it is safe to refresh from any live WebView load —
/// while the session cookies stay exactly as captured. Nothing is
/// persisted when the WebView holds no clearance (a challenged or
/// logged-out load) or when nothing changed — and a `__cf_bm`-only
/// rotation never persists (see [mergeFurAffinityWebViewCookies]).
Future<void> syncFurAffinityCloudflareCookiesFromWebView(
  IdentityClient client,
) async {
  final Identity identity = client.identity;
  if (!isFurAffinityHost(identity.host)) return;
  final WebviewCookieManager cookieManager = WebviewCookieManager();
  final Map<String, String> live = {};
  for (final String url in captureUrlsForHost(identity.host)) {
    try {
      for (final Cookie cookie in await cookieManager.getCookies(url)) {
        if (cookie.name == 'cf_clearance' || cookie.name == '__cf_bm') {
          live[cookie.name] = cookie.value;
        }
      }
    } on Object catch (_) {
      // A failed read just skips this URL.
    }
  }
  if (live.isEmpty) return;
  final Map<String, String> headers = Map.of(identity.headers ?? {});
  final String? merged = mergeFurAffinityWebViewCookies(
    existing: headers[HttpHeaders.cookieHeader],
    live: live,
  );
  if (merged == null) return;
  headers[HttpHeaders.cookieHeader] = merged;
  // Silent: a clearance rotation is a header-only change — a
  // notified replace would rebuild the whole `Client`, closing its
  // Dio under any pending load (the loop in
  // `hidden_files/fa-home-failure-diagnosis.md` §1). See
  // [IdentityClient.replaceSilently].
  await client.replaceSilently(identity.copyWith(headers: headers));
}

/// Applies the stored `Cookie` header to a live Dio in memory,
/// returning whether the live header changed.
///
/// The live Dio froze its copy of the headers at construction, so
/// a rotation the hidden WebView solved (see
/// [syncFurAffinityCloudflareCookiesFromWebView]) never reaches it
/// until it is applied here — the same in-memory fold the Dio
/// interceptors do for `Set-Cookie` rotations (see
/// `createDefaultDio`). A null stored header applies nothing: the
/// live Dio keeps whatever it has (wiping it would drop the
/// session cookies too).
bool applyStoredCookieHeaderToDio(Dio dio, String? stored) {
  final String? live = dio.options.headers[HttpHeaders.cookieHeader] as String?;
  if (stored == null || stored == live) return false;
  dio.options.headers[HttpHeaders.cookieHeader] = stored;
  return true;
}

/// Decodes the result of `runJavaScriptReturningResult` for a string
/// expression (`navigator.userAgent`): on Android the value comes back
/// JSON-encoded (wrapped in quotes), on other platforms raw.
String? _decodeJavaScriptString(Object? result) {
  if (result is! String) return null;
  String value = result.trim();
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
