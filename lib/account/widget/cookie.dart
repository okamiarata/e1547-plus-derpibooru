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
import 'package:webview_flutter_android/webview_flutter_android.dart';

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
    this.expectedUsername,
    this.targetIdentity,
    this.navigationShortcuts = const [],
    this.pixivFamilyService = 'pixiv',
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
  /// `a` + `b`, or Philomena's session cookies).
  ///
  /// Saving is always manual: the page never saves or closes
  /// itself. The check button stays opaque and disabled until the
  /// capture is complete — session cookies with values, the
  /// bot-check clearance where the site issues one, and a loaded
  /// page that proves the login (see the `*CaptureSessionReady`
  /// helpers) — then it turns full color and only the user's tap
  /// saves, after re-verifying the same proof. Auto-saving on
  /// landing closed the Pixiv sign-in before its confirmation
  /// elements settled and stored a session whose browser check
  /// was already expired. When null (the generic Cloudflare-only
  /// page and the Nitter resolver), the same rule applies to the
  /// clearance/instance cookies instead of a session.
  final Set<String>? sessionCookieNames;

  /// Optional explanation shown above the WebView.
  final Widget? instructions;

  /// Cookie-harvest URLs overriding the identity host's (the
  /// Nitter challenge resolver captures an instance's cookies,
  /// not the Twitter identity host's).
  final List<String>? captureUrls;

  /// Username the signed-in page should name (Custom Host
  /// website sessions, whose cookie names are not known in
  /// advance). Part of the manual-save proof.
  final String? expectedUsername;

  /// Identity this capture belongs to: host, readiness,
  /// harvest and save all use it, whether or not it is the
  /// active Gallery identity (F-List lives in Characters and
  /// is never activated just to sign in). Null keeps the
  /// legacy active-identity behaviour for the generic
  /// Cloudflare page and the Nitter resolver.
  final Identity? targetIdentity;

  /// In-page navigation buttons above the WebView (Pixiv
  /// family: Pixiv / FANBOX / BOOTH). The capture WebView has
  /// no address bar, so without these the instruction "open
  /// FANBOX during the capture" was impossible to follow
  /// (phone 2026-12-11).
  final List<({String label, String url})> navigationShortcuts;

  /// Which Pixiv-family service this capture signs in on:
  /// 'pixiv', 'fanbox' or 'booth'. Same account, distinct
  /// session — FANBOX/BOOTH captures start on their own
  /// site and prove readiness with their own cookie, never
  /// Pixiv's (Okami 2026-12-11).
  final String pixivFamilyService;

  @override
  State<CookieCapturePage> createState() => _CookieCapturePageState();
}

class _CookieCapturePageState extends State<CookieCapturePage> {
  /// Host this capture is for: the target identity's, never
  /// silently the active Gallery source's.
  String get _targetHost =>
      widget.targetIdentity?.host ?? context.read<Client>().host;

  late final Logger logger = Logger('CookieCapture', {'host': _targetHost});

  late final WebViewController controller = _createController();

  // Whether the capture is complete enough to save (see
  // [_refreshReadiness]). The check button is opaque and disabled
  // until this is true; nothing ever saves or closes on its own.
  bool _sessionReady = false;

  // Pixiv-family per-service state from the last readiness
  // probe, shown as chips so FANBOX/BOOTH sign-in is visible
  // before saving instead of discovered locked afterwards.
  ({bool pixiv, bool fanbox, bool booth}) _familyStatus = (
    pixiv: false,
    fanbox: false,
    booth: false,
  );

  // Whether a readiness refresh is already running, so the poll
  // and page-finished callbacks cannot interleave cookie reads.
  bool _refreshingReadiness = false;

  // Whether the manual save tap is already running.
  bool _saving = false;

  // §135: the check lights only once the page finished
  // loading AND proves signed in — FANBOX lit it on a
  // blank still-loading page (meta marker present before
  // content), and the harvest raced the sign-in.
  bool _pageFinished = false;

  // Web Storage session entries from the last readiness
  // probe (SPA Custom Hosts such as FurTrack keep the login
  // there, not in cookies). Saved only on the manual tap.
  Map<String, String> _webStorage = const {};

  // Rule34 (§686/§687): API pair read only from the
  // Kurosearch Account page. Saved only on manual tap.
  ({String userId, String apiKey})? _rule34Credentials;

  // §681: manual user_id + api_key typed in the app when
  // Kurosearch Account does not show it. Complete pair only;
  // the check lights for it exactly like the page pair.
  ({String userId, String apiKey})? _rule34ManualCredentials;
  bool _rule34ManualOpen = false;

  bool get _checkReady => _sessionReady || _rule34ManualCredentials != null;
  final Map<String, int> _httpsUpgradeAttempts = {};

  // Confirmation elements and clearance cookies can settle after
  // onPageFinished, so readiness is polled while the page is open
  // instead of being judged once at landing.
  Timer? _readinessPoll;

  // Reddit: whether the capture already detoured to
  // old.reddit.com to mint `reddit_session` (see
  // [redditCaptureNeedsOldReddit]). Once only — if old Reddit
  // still does not mint it, the check simply never lights.
  bool _redditOldRedirected = false;

  // §1166 amendment: one fresh-login reload after
  // Inkbunny's Invalid request token rejection.
  bool _inkbunnyInvalidReloaded = false;
  bool _ehentaiExRedirected = false;

  // External identity-provider round-trip (Google sign-in):
  // the WebView left for the provider and came back to the
  // capture host. Part of the manual-save proof when the
  // returned SPA renders blank (Commissions.gg grey screen,
  // 2026-12-09); still never saves or closes by itself.
  bool _sawExternalAuth = false;
  bool _reloadedAfterAuth = false;

  // §351: consecutive finished Rule34 capture polls that
  // looked blank/grey or came back from Google without
  // credentials; two in a row raise the fallback banner.
  int _rule34BlankPolls = 0;

  // §527: one automatic grey-page recovery per capture
  // (drop Kurosearch's stale service worker/app-shell cache
  // and reload Preferences) before the banner. Reset when
  // the user taps Preferences/Reload themselves.
  bool _rule34RecoveryTried = false;

  // §253: blank-WebView guard — load progress and the last
  // main-frame error, with a Reload that re-runs the load.
  int _loadProgress = 0;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _readinessPoll = Timer.periodic(
      const Duration(seconds: 2),
      (_) => unawaited(_refreshReadiness()),
    );
  }

  @override
  void dispose() {
    _readinessPoll?.cancel();
    super.dispose();
  }

  // Built lazily on first use in build(): Theme.of() (an inherited
  // widget lookup) is not allowed in initState(), and this keeps the
  // controller creation exactly where the original code had it.
  WebViewController _createController() {
    late final WebViewController controller;
    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Theme.of(context).colorScheme.surface)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (NavigationRequest request) {
            final Uri? uri = Uri.tryParse(request.url);
            if (uri == null) return NavigationDecision.navigate;
            final String navHost = uri.host.toLowerCase();
            // §686/§687: Kurosearch only — never rule34.xxx
            // or the r34-react demo in the capture.
            if (isRule34Host(_targetHost) &&
                (navHost == 'rule34.xxx' ||
                    navHost == 'www.rule34.xxx' ||
                    navHost.endsWith('.github.io'))) {
              return NavigationDecision.prevent;
            }
            if (navHost == 'accounts.google.com' ||
                navHost == 'appleid.apple.com' ||
                (navHost.endsWith('.google.com') &&
                    uri.path.contains('/oauth'))) {
              _sawExternalAuth = true;
            }
            // §703: popup ads (Pawchive -> AliExpress) must
            // never replace the sign-in page: main-frame
            // navigation stays on the source host family
            // or a known identity-provider round-trip.
            if (!captureHostNavigationAllowed(_targetHost, uri)) {
              return NavigationDecision.prevent;
            }
            final String captureHost =
                Uri.tryParse(
                  widget.initialUrl ?? normalizeHostUrl(_targetHost),
                )?.host ??
                _targetHost;
            final Uri? upgraded = httpsCaptureUpgrade(uri, captureHost);
            if (upgraded == null) return NavigationDecision.navigate;
            final int attempts =
                (_httpsUpgradeAttempts[upgraded.toString()] ?? 0) + 1;
            _httpsUpgradeAttempts[upgraded.toString()] = attempts;
            if (attempts > 3) return NavigationDecision.prevent;
            unawaited(controller.loadRequest(upgraded));
            return NavigationDecision.prevent;
          },
          onProgress: (int progress) {
            if (mounted) setState(() => _loadProgress = progress);
          },
          onWebResourceError: (WebResourceError error) {
            // Main-frame failures leave a blank page (Rule34
            // sign-in, §253): surface them with Reload
            // instead of a silent white screen.
            if (error.isForMainFrame ?? true) {
              logger.warn('Capture page failed to load', {
                'url': error.url,
                'code': error.errorCode,
              });
              if (mounted) {
                setState(
                  () => _loadError =
                      'The page could not load '
                      '(${error.description}). Check the '
                      'connection and tap Reload.',
                );
              }
            }
          },
          onPageStarted: (String url) {
            _pageFinished = false;
            _rule34BlankPolls = 0;
            if (mounted) {
              setState(() {
                _loadError = null;
                if (_sessionReady) _sessionReady = false;
              });
            }
          },
          onPageFinished: (String url) {
            _pageFinished = true;
            if (mounted) setState(() => _loadProgress = 100);
            unawaited(_refreshReadiness(url));
          },
        ),
      );
    if (!widget.useDefaultUserAgent) {
      controller.setUserAgent(AppInfo.instance.userAgent);
    }
    // §681 root cause of the grey Kurosearch Account:
    // Firebase/Google sign-in runs through a cross-site
    // auth handler/iframe (firebaseapp.com) whose cookies
    // Android WebView blocks by default (third-party
    // cookies off), so the SPA never finishes auth and
    // paints grey. This capture WebView exists only for
    // the user's own sign-in, so accept them here; DOM
    // storage and multiple windows are already on in the
    // plugin. Sweep: every capture with a Google/Firebase
    // round-trip benefits, not just Rule34.
    final Object platform = controller.platform;
    if (platform is AndroidWebViewController) {
      unawaited(
        AndroidWebViewCookieManager(
          const PlatformWebViewCookieManagerCreationParams(),
        ).setAcceptThirdPartyCookies(platform, true).catchError((Object _) {}),
      );
    }
    // The stale Cloudflare clearance is dropped before the sign-in
    // page loads (see [clearCloudflareCookiesForHost]); the page
    // itself loads once that is done, so the challenge it presents
    // is always fresh.
    unawaited(_clearThenLoad(controller));
    return controller;
  }

  Future<void> _clearThenLoad(WebViewController controller) async {
    // §253: never let a stuck cookie clear keep the page
    // blank forever — load anyway after a short wait.
    try {
      await clearCloudflareCookiesForHost(
        _targetHost,
      ).timeout(const Duration(seconds: 5));
    } on Object catch (_) {
      // Load with whatever cookies exist.
    }
    // §1158: seed the stored session into the capture jar
    // before loading, so Reconnect opens signed in instead
    // of on Log In. Cloudflare cookies stay cleared (fresh
    // challenge); values never log.
    // §1451: nhentai reconnect must reach a fresh
    // login form, not re-save the seeded dead pair.
    if (isNhentaiHost(_targetHost)) {
      try {
        await clearCaptureCookiesForHost(
          _targetHost,
          nhentaiCaptureClearCookieNames,
        ).timeout(const Duration(seconds: 5));
      } on Object catch (_) {}
    }
    final Identity? target = widget.targetIdentity;
    if (target != null && captureSeedsStoredSession(_targetHost)) {
      final Map<String, String> stored = storedWebsiteSessionCookies(target);
      // §1166 amendment: seed only the sign-in twin, never
      // www+apex duplicates of the same session cookie
      // (duplicate `sess` -> Inkbunny Invalid request).
      final bool family =
          isPixivHost(_targetHost) ||
          isBoothHost(_targetHost) ||
          isFanboxHost(_targetHost);
      // §1314: family seeds once per cookie on the
      // parent domain, never booth.pm+accounts.booth.pm
      // duplicates beside a guest parent-domain mint.
      final List<Cookie> seed = family
          ? [
              for (final s in pixivFamilySeedCookies(stored))
                Cookie(s.name, s.value)
                  ..domain = s.domain
                  ..path = '/'
                  ..secure = true,
            ]
          : [
              for (final String domain in captureSeedDomains(
                signInUrl: widget.initialUrl ?? normalizeHostUrl(_targetHost),
                captureUrls: captureUrlsForHost(_targetHost),
              ))
                for (final MapEntry<String, String> e in stored.entries)
                  if (!isCloudflareCookie(e.key))
                    Cookie(e.key, e.value)
                      // §1394: nhentai tokens on the parent
                      // domain (apex + www), never host-only.
                      ..domain = captureSeedDomainForHost(_targetHost, domain)
                      ..path = '/'
                      ..secure = true,
            ];
      if (seed.isNotEmpty) {
        try {
          await WebviewCookieManager().setCookies(seed);
          Logger('SessionDetect').info(
            'SessionDetect leg host=$_targetHost '
            'stored=present seeded=true',
          );
        } on Object {
          // Seeding failure never blocks sign-in.
        }
      }
    }
    if (!mounted) return;
    final Uri initial = Uri.parse(
      widget.initialUrl ?? normalizeHostUrl(_targetHost),
    );
    await controller.loadRequest(
      httpsCaptureUpgrade(initial, initial.host) ?? initial,
    );
  }

  /// Reads every cookie the WebView holds for the capture host:
  /// the host itself, its `www.` variant (the login page lives
  /// there after the redirect, and cookies set host-only for it
  /// are invisible to a query for the bare host), and the WebView's
  /// current URL when it differs. Later entries win on name clash.
  Future<List<Cookie>> _readCaptureCookies() async {
    final WebviewCookieManager cookieManager = WebviewCookieManager();
    String? currentUrl;
    try {
      currentUrl = (await controller.currentUrl())?.toString();
    } on Object catch (_) {
      currentUrl = null;
    }
    final List<({String origin, List<Cookie> cookies})> harvests = [];
    for (final String url
        in widget.captureUrls ??
            captureUrlsForHost(_targetHost, currentUrl: currentUrl)) {
      try {
        harvests.add((
          origin: url,
          cookies: await cookieManager.getCookies(url),
        ));
      } on Object catch (_) {
        // A failed read just skips this URL.
      }
    }
    return scopeCaptureHarvest(harvests);
  }

  /// The HTML of the page the capture WebView currently shows, or
  /// null when it cannot be read. `outerHTML` comes back
  /// JSON-encoded on Android (see [_decodeJavaScriptString]).
  Future<String?> _readCapturePageHtml([String? pageUrl]) async {
    // §686/§687: probe only Kurosearch pages; never
    // rule34.xxx/Google/external auth pages.
    if (isRule34Host(_targetHost) && pageUrl != null) {
      final Uri? uri = Uri.tryParse(pageUrl);
      if (uri == null || !isRule34CapturePageUrl(uri)) return null;
    }
    // Pixiv family: small marker probe first — the SPA
    // outerHTML is heavy and serializes the FANBOX
    // isLoggedIn meta marker with &quot; quotes, which kept
    // the save check opaque on the signed-in home.
    if (isRule34Host(_targetHost)) {
      // §254: typed credential fields are not in
      // outerHTML, so probe them explicitly (never the
      // login password: descriptor-gated in the script).
      try {
        final Object probe = await controller.runJavaScriptReturningResult(
          rule34CaptureProbeScript,
        );
        final String? text = _decodeJavaScriptString(probe);
        if (text != null && text.trim().isNotEmpty) return text;
      } on Object catch (_) {
        // Fall through to outerHTML.
      }
    }
    if (isPixivHost(_targetHost) ||
        isBoothHost(_targetHost) ||
        isFanboxHost(_targetHost)) {
      try {
        final Object probe = await controller.runJavaScriptReturningResult(
          pixivFamilyCaptureProbeScript,
        );
        final String? text = _decodeJavaScriptString(probe);
        if (text != null && text.trim().isNotEmpty) return text;
      } on Object catch (_) {
        // Fall through to outerHTML.
      }
    }
    try {
      final Object result = await controller.runJavaScriptReturningResult(
        'document.documentElement.outerHTML',
      );
      final String? html = _decodeJavaScriptString(result);
      if (html != null && html.isNotEmpty) return html;
      // outerHTML can be too large to bridge on heavy SPA
      // homes: fall back to visible text + link hrefs, which
      // carry the signed-in markers readiness checks for.
      final Object probe = await controller.runJavaScriptReturningResult(
        'document.body.innerText + " " + '
        'Array.from(document.querySelectorAll("a")).map(a=>a.href).join(" ")',
      );
      return _decodeJavaScriptString(probe);
    } on Object catch (e, stacktrace) {
      logger.warn('Failed to read capture page HTML', null, e, stacktrace);
      return null;
    }
  }

  bool get _usesWebStorageProof =>
      isCustomHostWebsiteSessionHost(_targetHost) ||
      isSoFurryHost(_targetHost) ||
      isTailspaceHost(_targetHost) ||
      isFListHost(_targetHost) ||
      isDanbooruUploadHost(_targetHost) ||
      // §703: the §701 manual-proof presets were missing
      // here, so their Web Storage was never probed or
      // saved — MangaDex keeps its login token in local
      // storage (auth._token.local), so its confirmer
      // check stayed opaque even signed in.
      isNewgroundsHost(_targetHost) ||
      isPawpalzHost(_targetHost) ||
      isHanimeHost(_targetHost) ||
      isSheezyHost(_targetHost) ||
      isTumblrHost(_targetHost) ||
      isMangaDexHost(_targetHost) ||
      // §736: ToonKotsu was missing here and in the
      // readiness branch, so its check never lit.
      isToonkotsuHost(_targetHost) ||
      // §819: Picarto/Itaku/Pawchive joined the
      // readiness branch in §766 but not this probe
      // list, so their page was read as outerHTML:
      // the SPA's hidden login modal (password field
      // + Log in text in script/DOM) vetoed the
      // signed-in proof and the check stayed opaque
      // with the session visible (Okami 2026-12-20
      // 15:24 CST, Picarto avatar + bell). Visible
      // text + hrefs probe like their §701 sisters.
      isPicartoHost(_targetHost) ||
      isItakuHost(_targetHost) ||
      isPawchiveHost(_targetHost) ||
      // §1037: the §1007/§1008/§1010/§1011 manga
      // web-session presets were missing here and in
      // the readiness branch below, so MyMangaGallery's
      // check stayed opaque signed in (Okami
      // 2026-12-25 20:27 CST) — the §701/§736/§766
      // omission again. Visible-text probe + manual
      // proof like their sisters; HentaiDB is
      // guest-only and stays out.
      isMyGalleryHost(_targetHost) ||
      isNhentaiHost(_targetHost) ||
      isTmoHentaiHost(_targetHost) ||
      isComixHost(_targetHost) ||
      isBatCaveHost(_targetHost) ||
      // §1097: Hanimu SPA capture; visible-text
      // probe, proof is /api/me below.
      isHanimuHost(_targetHost);

  /// Visible-text + Web Storage probe for SPA website
  /// sessions (see [customHostCaptureProbeScript]). Only runs
  /// on the capture host's own page; a failed probe proves
  /// nothing and keeps the check opaque.
  Future<({String pageHtml, Map<String, String> webStorage})?>
  _readCaptureProbe() async {
    try {
      final Object result = await controller.runJavaScriptReturningResult(
        // §1449: MangaDex ships the small header probe,
        // never the whole SPA body (see script doc).
        isMangaDexHost(_targetHost)
            ? mangaDexCaptureProbeScript
            : customHostCaptureProbeScript,
      );
      final String? text = _decodeJavaScriptString(result);
      if (text == null || text.isEmpty) return null;
      return parseCustomHostCaptureProbe(text);
    } on Object catch (e, stacktrace) {
      logger.warn('Failed to read capture probe', null, e, stacktrace);
      return null;
    }
  }

  /// Saves [cookies] into the target identity's headers
  /// (merging with its stored `Cookie` header) and reads back
  /// the WebView's browser user agent when capturing all
  /// cookies. Returns whether anything was saved. The active
  /// Gallery identity is never touched unless it is the
  /// target.
  Future<bool> _saveCapture(BuildContext context, List<Cookie> cookies) async {
    final IdentityClient client = context.read<IdentityClient>();
    final Identity target =
        widget.targetIdentity ??
        await client.storedIdentity(client.identity.id) ??
        client.identity;
    String? userAgent;
    if (widget.captureAllCookies) {
      // The WebView's real browser user agent: Dio must present
      // the same agent the bot check was solved under, or the
      // HTML calls are denied too. Read back from the page;
      // failure here is not fatal (the cookies matter most).
      try {
        final Object result = await controller.runJavaScriptReturningResult(
          'navigator.userAgent',
        );
        userAgent = _decodeJavaScriptString(result);
      } on Exception catch (e, stacktrace) {
        logger.warn('Failed to read WebView user agent', null, e, stacktrace);
      }
    }
    if (!context.mounted) return false;
    if (isRule34Host(_targetHost)) {
      final ({String userId, String apiKey})? credentials =
          _rule34ManualCredentials ?? _rule34Credentials;
      // §686/§687: only the pair saves (manual or shown on
      // Kurosearch Account); no website session is kept.
      if (credentials == null) return false;
      return saveRule34CredentialsToIdentity(
        client: client,
        target: target,
        credentials: credentials,
        userAgent: userAgent,
      );
    }
    return saveCapturedCookiesToIdentity(
      client: client,
      target: target,
      cookies: cookies,
      captureAllCookies: widget.captureAllCookies,
      sessionCookieNames: widget.sessionCookieNames ?? const {},
      userAgent: userAgent,
      webStorage: _usesWebStorageProof ? _webStorage : const {},
    );
  }

  /// Saves the cookies the WebView currently holds into the
  /// target identity's headers. Returns whether anything was saved.
  Future<bool> setCookies(BuildContext context) async {
    final List<Cookie> cookies = await _readCaptureCookies();
    if (!context.mounted) return false;
    return _saveCapture(context, cookies);
  }

  /// §527 Rule34 grey-page handling: Preferences blank/grey,
  /// unreadable, or never finishing (stale PWA service
  /// worker/app-shell cache in the WebView — phone
  /// 2026-12-16: grey page, dim check, no banner) first
  /// gets one automatic recovery (drop that origin's
  /// service workers + Cache Storage, reload Preferences;
  /// localStorage untouched), then the honest fallback
  /// banner with Preferences / Reload and the manual paste
  /// route. Never rule34.xxx, never saves anything.
  Future<void> _rule34BlankCheck({
    required String? html,
    required String? url,
    required bool ready,
  }) async {
    if (ready) {
      _rule34BlankPolls = 0;
      return;
    }
    // Never interrupt an external sign-in round-trip
    // (Google/Apple): its page is intentionally unreadable
    // here and is not a grey Preferences page.
    final Uri? current = Uri.tryParse(url ?? '');
    if (current != null &&
        current.host.isNotEmpty &&
        !isRule34CapturePageUrl(current) &&
        !isRule34AuthHandlerUrl(current)) {
      _rule34BlankPolls = 0;
      return;
    }
    final bool returnedToPreferences =
        _sawExternalAuth && url != null && url.contains('kurosearch.com');
    final bool blank =
        returnedToPreferences ||
        (current != null && isRule34AuthHandlerUrl(current)) ||
        html == null ||
        rule34CaptureNeedsFallback(pageHtml: html, pageUrl: url);
    // A page still loading normally gets its time; only a
    // finished blank, an unreadable page, or a load that
    // never finishes across polls counts as grey.
    if (!blank || (_pageFinished == false && _rule34BlankPolls < 3)) {
      if (!blank) _rule34BlankPolls = 0;
      if (blank) _rule34BlankPolls++;
      return;
    }
    _rule34BlankPolls++;
    if (_rule34BlankPolls < 2) return;
    if (!_rule34RecoveryTried) {
      _rule34RecoveryTried = true;
      _rule34BlankPolls = 0;
      final Uri? uri = Uri.tryParse(url ?? '');
      if (uri != null && isRule34CapturePageUrl(uri)) {
        try {
          await controller.runJavaScriptReturningResult(
            rule34CaptureRecoveryScript,
          );
        } on Object catch (_) {
          // Reload anyway; the banner is the next step.
        }
      }
      if (mounted) {
        await controller.loadRequest(Uri.parse(rule34KurosearchAccountUrl));
      }
      return;
    }
    if (mounted && _loadError == null) {
      setState(() {
        _loadError =
            'Kurosearch Account did not load (grey page) '
            'or Google sign-in did not provide Rule34 '
            'credentials — Google only syncs Kurosearch '
            'preferences. Tap Account or Reload to '
            'retry, or enter your user_id and api_key '
            'manually below and tap the lit check. Nothing '
            'was saved.';
        // §681: the manual form is the way out of the
        // grey page; open it with the banner.
        _rule34ManualOpen = true;
      });
    }
  }

  /// Re-checks whether the capture is complete, lighting the
  /// check button when it is. Never saves and never closes: the
  /// user taps the check to save (see [_saveFromCheckButton]).
  ///
  /// FurAffinity needs the session values, a captured
  /// `cf_clearance`, and a page proving the login; Pixiv needs
  /// the signed session value and page proof (its www may issue
  /// no clearance at all — one harvested from the accounts host
  /// must never be saved, see [scopeCaptureHarvest]); Reddit needs
  /// `reddit_session` plus its page proof (detouring once to
  /// old.reddit.com to mint it when only `token_v2` exists);
  /// Philomena needs a session cookie off the sign-in form with
  /// the CSRF meta present. The generic Cloudflare page needs a
  /// captured clearance, and the Nitter resolver a non-challenge
  /// page with instance cookies. A page that cannot be read
  /// proves nothing and keeps the check disabled.
  Future<void> _refreshReadiness([String? finishedUrl]) async {
    if (_refreshingReadiness || !mounted) return;
    _refreshingReadiness = true;
    try {
      // §1137: adblock in-page popunders (Pawchive
      // AliExpress) on every poll. §1184: scroll
      // unlock for fixed-height login pages.
      try {
        await controller.runJavaScript(captureAdblockScript(_targetHost));
        await controller.runJavaScript(captureScrollUnlockScript);
      } on Object {
        // A failed injection proves nothing extra.
      }
      final String host = _targetHost;
      final List<Cookie> cookies = await _readCaptureCookies();
      if (!mounted) return;
      final Map<String, String> byName = {};
      for (final Cookie cookie in cookies) {
        final String value = cookie.name == 'PHPSESSID'
            ? normalizePixivSessionCookieValue(cookie.value)
            : cookie.value;
        final String? existing = byName[cookie.name];
        // Pixiv harvests www + accounts: a guest PHPSESSID mint
        // from one host must not overwrite the signed-in
        // `<userId>_<token>` value from the other (phone
        // evidence 2026-12-07: signed-in home, check stayed
        // opaque despite the Latest-works marker). Judge the
        // normalized value: an encoded separator
        // (`4242%5Ftoken`) is signed too.
        if (cookie.name == 'PHPSESSID' &&
            isSignedPixivSessionCookieValue(existing) &&
            !isSignedPixivSessionCookieValue(value)) {
          continue;
        }
        byName[cookie.name] = value;
      }
      String? url = finishedUrl;
      if (url == null) {
        try {
          url = (await controller.currentUrl())?.toString();
        } on Object catch (_) {
          url = null;
        }
      }
      if (!mounted) return;
      String? html;
      if (_usesWebStorageProof) {
        final probe = await _readCaptureProbe();
        if (!mounted) return;
        if (probe != null) {
          html = probe.pageHtml;
          _webStorage = probe.webStorage;
        }
      } else {
        html = await _readCapturePageHtml(url);
        if (!mounted) return;
      }

      // §1166 amendment: Inkbunny Invalid request = login
      // token no longer matches the jar session cookie;
      // reload a fresh login.php once, then banner.
      if (isInkbunnyHost(host) &&
          inkbunnyCaptureInvalidRequest(pageHtml: html, pageUrl: url)) {
        Logger('SessionDetect').info(
          'SessionDetect leg host=$host '
          'outcome=invalid-request '
          'reloaded=$_inkbunnyInvalidReloaded '
          'cookies=${(byName.keys.toList()..sort()).join(',')}',
        );
        if (!_inkbunnyInvalidReloaded) {
          _inkbunnyInvalidReloaded = true;
          await controller.loadRequest(Uri.parse(inkbunnyLoginUrl));
          return;
        }
        if (mounted && _loadError == null) {
          setState(
            () => _loadError =
                'Inkbunny rejected the login token again. '
                'Reload the sign-in page and sign in on the '
                'fresh page; nothing was saved.',
          );
        }
      }

      if (isPixivHost(host) || isBoothHost(host) || isFanboxHost(host)) {
        // Chips and check share one proof for the service
        // being captured (see pixivFamilyCaptureStatus).
        final status = pixivFamilyCaptureStatus(
          byName,
          service: widget.pixivFamilyService,
          pageHtml: html,
          pageUrl: url,
        );
        if (mounted && status != _familyStatus) {
          setState(() => _familyStatus = status);
        }
      }
      bool ready = false;
      if (html != null) {
        if (isFurAffinityHost(host)) {
          ready = furAffinityCaptureSessionReady(
            cookies: byName,
            pageHtml: html,
          );
        } else if (isPixivHost(host) ||
            isBoothHost(host) ||
            isFanboxHost(host)) {
          ready = pixivFamilyServiceCaptureReady(
            service: widget.pixivFamilyService,
            cookies: byName,
            pageHtml: html,
            pageUrl: url,
          );
        } else if (isRedditHost(host)) {
          if (!_redditOldRedirected &&
              redditCaptureNeedsOldReddit(
                presentCookieNames: byName.keys,
                pageHtml: html,
                pageUrl: url,
              )) {
            // Signed in on the modern site, but only `token_v2`
            // was minted: old.reddit.com mints the
            // `reddit_session` cookie the JSON reads need, under
            // the same login. Navigation only — still no save.
            _redditOldRedirected = true;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(context.tr('Finishing sign-in on old Reddit…')),
              ),
            );
            await controller.loadRequest(Uri.parse('https://old.reddit.com/'));
            return;
          }
          ready = redditCaptureSessionReady(
            cookies: byName,
            pageHtml: html,
            pageUrl: url,
          );
        } else if (isPhilomenaHost(host)) {
          ready = philomenaCaptureSessionReady(
            cookies: byName,
            pageHtml: html,
            pageUrl: url,
          );
        } else if (isRule34Host(host)) {
          // §502: ready only when Kurosearch Account shows
          // the complete credentials entered/saved there;
          // Google sign-in alone never lights the check.
          _rule34Credentials = parseRule34CredentialsFromPage(
            html,
            pageUrl: url,
          );
          ready = _rule34Credentials != null;
          // §351/§527 anti-grey: blank/grey Preferences,
          // a Google WebView block, or landing back on
          // Preferences after Google without the pair gets
          // one automatic recovery, then the honest banner
          // — never a grey page forever, never rule34.xxx.
          await _rule34BlankCheck(html: html, url: url, ready: ready);
          if (!mounted) return;
        } else if (isWeasylHost(host)) {
          ready = weasylCaptureSessionReady(
            cookies: byName,
            pageHtml: html,
            expectedUsername: widget.expectedUsername,
          );
        } else if (isInkbunnyHost(host)) {
          ready = inkbunnyCaptureSessionReady(
            cookies: byName,
            pageHtml: html,
            expectedUsername: widget.expectedUsername,
          );
        } else if (isItchHost(host)) {
          ready = itchCaptureSessionReady(
            cookies: byName,
            pageHtml: html,
            pageUrl: url,
            expectedUsername: widget.expectedUsername,
          );
        } else if (isWildDreamHost(host)) {
          ready = wildDreamCaptureSessionReady(
            cookies: byName,
            pageHtml: html,
            pageUrl: url,
          );
          // §504: wdlogin answering 500 is a dead end with an
          // opaque check; offer the www home route instead.
          if (_pageFinished &&
              wildDreamCaptureNeedsHomeFallback(pageHtml: html, pageUrl: url) &&
              mounted &&
              _loadError == null) {
            setState(
              () => _loadError =
                  'WildDream login answered 500. Tap WildDream '
                  'Home and use Log in or Register there — '
                  'opening the login page directly fails. '
                  'Nothing was saved.',
            );
          }
        } else if (isCustomHostWebsiteSessionHost(host) ||
            isSoFurryHost(host) ||
            isTailspaceHost(host) ||
            isFListHost(host) ||
            // §699: Danbooru-family website session uses
            // the same manual proof (candidate cookie +
            // signed-in page), never a guest cookie.
            isDanbooruUploadHost(host) ||
            // §701: website-session presets (Newgrounds,
            // PawPalz, Hanime, Sheezy, Tumblr, MangaDex)
            // fell through to the empty sessionCookieNames
            // branch, so the check stayed opaque forever
            // even signed in. Same manual proof.
            isNewgroundsHost(host) ||
            isPawpalzHost(host) ||
            isHanimeHost(host) ||
            isSheezyHost(host) ||
            isTumblrHost(host) ||
            isMangaDexHost(host) ||
            isToonkotsuHost(host) ||
            // §766: Picarto/Itaku/Pawchive were missing
            // from this list, so §760's proof never ran
            // in Gallery and the check stayed opaque.
            isPicartoHost(host) ||
            isItakuHost(host) ||
            isPawchiveHost(host) ||
            // §1037: see the probe list above.
            isMyGalleryHost(host) ||
            isNhentaiHost(host) ||
            isTmoHentaiHost(host) ||
            isComixHost(host) ||
            isBatCaveHost(host) ||
            isHanimuHost(host)) {
          if (!_ehentaiExRedirected &&
              ehentaiCaptureNeedsExhentaiDetour(
                cookies: byName,
                pageHtml: html,
                pageUrl: url,
                host: host,
              )) {
            // §260: forum says Logged in but igneous is not
            // minted yet; exhentai.org mints it under the
            // same login. Navigation only — still no save.
            _ehentaiExRedirected = true;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(context.tr('Finishing sign-in on ExHentai…')),
              ),
            );
            await controller.loadRequest(Uri.parse('https://exhentai.org/'));
            return;
          }
          ready = customHostCaptureSessionReady(
            cookies: byName,
            pageHtml: html,
            pageUrl: url,
            expectedUsername: widget.expectedUsername,
            webStorage: _webStorage,
            host: host,
            returnedFromExternalAuth: _sawExternalAuth,
          );
          // §1097: Hanimu's proof is /api/me naming
          // user.username (guest answers null), never
          // the generic marker scan, which excludes
          // hanimu.tv. The check stays opaque until
          // the real session answers; saving is still
          // only the manual checkmark tap.
          if (!ready && isHanimuHost(host) && byName.isNotEmpty) {
            ready = await hanimuSessionAuthenticated(byName);
            if (!mounted) return;
          }
          // §1449: MangaDex proof is /user/me with the
          // page's own token when the marker scan stays
          // dark on a signed-in header (avatar visible,
          // check opaque). Guest token absence/401
          // never lights it.
          if (!ready && isMangaDexHost(host)) {
            ready = await mangaDexSessionAuthenticated(_webStorage);
            if (!mounted) return;
          }
          // Grey/blank SPA after the provider round-trip:
          // reload the returned page once so it can render
          // (and prove the login visibly). Navigation only.
          if (_sawExternalAuth &&
              !_reloadedAfterAuth &&
              html.trim().isEmpty &&
              url != null &&
              bareCustomHostName(Uri.tryParse(url)?.host ?? '') ==
                  bareCustomHostName(host)) {
            _reloadedAfterAuth = true;
            await controller.loadRequest(Uri.parse(url));
          }
        } else if (widget.captureUrls != null) {
          // Nitter challenge resolver: results loaded (no bot
          // check page) and the instance set cookies to keep.
          ready = cookies.isNotEmpty && !isNitterChallengeHtml(html);
        } else if (widget.sessionCookieNames != null) {
          final Set<String> names = widget.sessionCookieNames!;
          ready = names.any((name) => (byName[name] ?? '').isNotEmpty);
        } else {
          // Generic Cloudflare-only capture: the clearance itself
          // is the thing being saved.
          ready =
              (byName['cf_clearance'] ?? '').isNotEmpty &&
              !isFurAffinityChallengeHtml(html);
        }
      }
      // §527: an unreadable Rule34 page (html null) is grey
      // too — it used to skip every fallback and sit grey
      // with a dim check forever.
      if (html == null && isRule34Host(host)) {
        await _rule34BlankCheck(html: null, url: url, ready: false);
        if (!mounted) return;
      }
      // §527: Kurosearch is a hash-routed SPA; same-document
      // navigation to #/preferences can fire onPageStarted
      // without onPageFinished, leaving _pageFinished false
      // and the check dim even with the complete pair on
      // the page. The pair itself is the proof.
      ready =
          ready &&
          (_pageFinished ||
              (isRule34Host(host) && _rule34Credentials != null) ||
              // §665: Derpibooru signed-in home can keep
              // loading subresources long after the header
              // proves the session; onPageFinished never
              // fired and the check stayed opaque. The
              // signed-in proof itself is complete-page
              // evidence, guest cookies on the login form
              // still prove nothing.
              (isPhilomenaHost(host) &&
                  html != null &&
                  philomenaPageShowsSignedIn(html)) ||
              // §1039: Comix's SPA home (ads, announcements)
              // can keep loading subresources after the
              // signed-in header + Reading History prove
              // the session (§1039 proof in
              // customHostCaptureSessionReady, which
              // already vetoes guest/login pages); the
              // proof itself is complete-page evidence.
              (isComixHost(host) && html != null) ||
              // §1040: nhentai's home (ads, Popular Now
              // thumbnails) can likewise keep loading
              // subresources after the signed-in nav
              // proves the session (§1040 proof above,
              // which vetoes guest/login pages).
              (isNhentaiHost(host) && html != null) ||
              // §1041: TMOHentai's home (covers, ads) can
              // likewise keep loading subresources after
              // the signed-in nav proves the session
              // (§1041 proof above, which vetoes
              // guest/login pages).
              (isTmoHentaiHost(host) && html != null) ||
              // §1097: Hanimu's SPA can keep loading
              // after /api/me already proved the
              // session; the proof is complete evidence.
              (isHanimuHost(host) && html != null) ||
              // §1403: MangaDex's SPA home (ads, covers)
              // can keep loading subresources after the
              // signed-in avatar + token proof (§1393/
              // §1403, which vetoes guest/login pages);
              // the proof itself is complete evidence,
              // like Comix/nhentai above.
              (isMangaDexHost(host) && html != null));
      if (mounted && ready != _sessionReady) {
        // §1037: named detection leg, no values (the
        // §969 streaming twin), so a check that stays
        // opaque names its host in the exported log.
        Logger('SessionDetect').info(
          'SessionDetect leg host=$host '
          'outcome=${ready ? 'ready' : 'waiting'}'
          // §1449: name the MangaDex token leg, no values.
          '${isMangaDexHost(host) ? ' token=${mangaDexStorageHasToken(_webStorage) ? 'present' : 'absent'}' : ''}',
        );
        setState(() => _sessionReady = ready);
      }
    } finally {
      _refreshingReadiness = false;
    }
  }

  /// The manual save: re-verifies readiness against fresh cookies
  /// and page proof, and only then saves and closes. An
  /// incomplete capture is never saved — the page stays open with
  /// the check disabled until the session and clearance settle.
  Future<void> _saveFromCheckButton() async {
    if (_saving || !_checkReady) return;
    _saving = true;
    try {
      // §681: a manually typed pair is validated against
      // the official API before anything saves; a refused
      // pair stays on screen with the honest reason.
      final ({String userId, String apiKey})? manual = _rule34ManualCredentials;
      if (manual != null) {
        final String? problem = await validateRule34Credentials(manual);
        if (!mounted) return;
        if (problem != null) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(context.tr(problem))));
          return;
        }
      }
      await _refreshReadiness();
      if (!mounted) return;
      if (!_checkReady) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr(
                'Session is not ready yet — wait for the check button to light up, then tap it.',
              ),
            ),
          ),
        );
        return;
      }
      // Same account, separate sign-ins: saving with only
      // Pixiv signed in leaves FANBOX/BOOTH locked, which
      // read as a broken feed afterwards (phone 2026-12-11).
      // Warn once; saving anyway stays possible (Pixiv-only
      // use is legitimate), nothing auto-saves or closes.
      if (widget.pixivFamilyService == 'pixiv' &&
          (isPixivHost(_targetHost) ||
              isBoothHost(_targetHost) ||
              isFanboxHost(_targetHost)) &&
          (!_familyStatus.fanbox || !_familyStatus.booth)) {
        final String missing = [
          if (!_familyStatus.fanbox) 'FANBOX',
          if (!_familyStatus.booth) 'BOOTH',
        ].join(' and ');
        final bool? saveAnyway = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('$missing not signed in yet'),
            content: Text(
              '$missing uses your Pixiv account, but needs its '
              'own sign-in on $missing itself before its '
              'session can be saved. Tap the $missing button '
              'above, sign in there with the same Pixiv '
              'account, then tap the check again — or save '
              'only Pixiv now.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text('Go to $missing'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(context.tr('Save Pixiv only')),
              ),
            ],
          ),
        );
        if (!mounted) return;
        if (saveAnyway != true) {
          await controller.loadRequest(
            Uri.parse(!_familyStatus.fanbox ? fanboxHomeUrl : boothHomeUrl),
          );
          return;
        }
      }
      final NavigatorState navigator = Navigator.of(context);
      bool saved = false;
      try {
        saved = await setCookies(context);
      } on Exception catch (e, stacktrace) {
        logger.error('Failed to capture cookies', null, e, stacktrace);
      }
      if (!mounted) return;
      if (!saved) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr(
                'Nothing was saved — the session is incomplete. Finish signing in, then tap the check again.',
              ),
            ),
          ),
        );
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.sessionCookieNames == null
                ? 'Cookies saved'
                : 'Website session saved',
          ),
        ),
      );
      await navigator.maybePop();
    } finally {
      _saving = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(leading: const PageCloseButton(), title: widget.title),
      // §604: the playback bar overlays the Navigator, so
      // it covered the check button and the WebView's
      // bottom rows. Body ends above the bar (web content
      // scrolls clear) and the check rests above it.
      body: PlaybackBodyPadding(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.instructions != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: widget.instructions!,
              ),
            // §1156: mobile twin of the desktop banner —
            // a stored session shows as already saved on
            // reopening sign-in (Picarto reference), and
            // leaving without the check keeps it.
            if (widget.targetIdentity != null &&
                hasStoredWebsiteSession(widget.targetIdentity!))
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Text(
                  context.tr(
                    'A session for this source is already saved in FluffyHoofs. This page may ask you to sign in again to reconnect it; leaving without the check keeps the saved session.',
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            if (widget.navigationShortcuts.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final shortcut in widget.navigationShortcuts)
                      OutlinedButton(
                        onPressed: () => unawaited(
                          controller.loadRequest(Uri.parse(shortcut.url)),
                        ),
                        child: Text(shortcut.label),
                      ),
                  ],
                ),
              ),
            if (isPixivHost(_targetHost) ||
                isBoothHost(_targetHost) ||
                isFanboxHost(_targetHost))
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Wrap(
                  spacing: 8,
                  children: [
                    for (final (label, done) in [
                      ('Pixiv', _familyStatus.pixiv),
                      ('FANBOX', _familyStatus.fanbox),
                      ('BOOTH', _familyStatus.booth),
                    ])
                      // §135: the page being signed in is not a
                      // saved session. Nothing reads "signed
                      // in" until the check button saves it;
                      // before that it is only ready to save.
                      Chip(
                        avatar: Icon(
                          done
                              ? Icons.schedule_outlined
                              : Icons.circle_outlined,
                          size: 18,
                        ),
                        label: Text(
                          done ? '$label ready to save' : '$label pending',
                        ),
                      ),
                  ],
                ),
              ),
            if (_loadProgress < 100)
              LinearProgressIndicator(value: _loadProgress / 100),
            if (_loadError != null)
              MaterialBanner(
                content: Text(context.tr(_loadError!)),
                actions: [
                  if (isRule34Host(_targetHost))
                    TextButton(
                      onPressed: () {
                        // §527: a manual retry earns a fresh
                        // automatic grey-page recovery cycle.
                        _rule34RecoveryTried = false;
                        _rule34BlankPolls = 0;
                        unawaited(
                          controller.loadRequest(
                            Uri.parse(rule34KurosearchAccountUrl),
                          ),
                        );
                      },
                      child: Text(context.tr('Preferences')),
                    ),
                  if (isWildDreamHost(_targetHost))
                    TextButton(
                      onPressed: () => unawaited(
                        controller.loadRequest(Uri.parse(wildDreamHomeUrl)),
                      ),
                      child: Text(context.tr('WildDream Home')),
                    ),
                  TextButton(
                    onPressed: () {
                      _rule34RecoveryTried = false;
                      _rule34BlankPolls = 0;
                      unawaited(_clearThenLoad(controller));
                    },
                    child: Text(context.tr('Reload')),
                  ),
                ],
              ),
            if (isRule34Host(_targetHost)) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () =>
                        setState(() => _rule34ManualOpen = !_rule34ManualOpen),
                    icon: Icon(
                      _rule34ManualOpen
                          ? Icons.expand_less
                          : Icons.keyboard_outlined,
                    ),
                    label: Text(context.tr('Enter user_id + api_key manually')),
                  ),
                ),
              ),
              if (_rule34ManualOpen)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Rule34ManualCredentialsForm(
                    onChanged: (pair) {
                      if (pair != _rule34ManualCredentials && mounted) {
                        setState(() => _rule34ManualCredentials = pair);
                      }
                    },
                  ),
                ),
            ],
            Expanded(child: WebViewWidget(controller: controller)),
          ],
        ),
      ),
      floatingActionButtonLocation: Handedness.of(
        context,
      ).floatingActionButtonLocation,
      floatingActionButton: PlaybackFabPadding(
        child: Opacity(
          // Opaque while the session/clearance are incomplete, full
          // color once they are ready to save.
          opacity: _checkReady && !_saving ? 1 : 0.35,
          child: FloatingActionButton(
            onPressed: _checkReady && !_saving
                ? () => unawaited(_saveFromCheckButton())
                : null,
            child: const Icon(Icons.check),
          ),
        ),
      ),
    );
  }
}

/// §681 manual Rule34 pair form, shared by the mobile
/// capture page and the desktop capture page: shown when
/// Kurosearch Account stays grey, so the user never
/// has to leave for Edit account. Reports the complete
/// pair (or null while incomplete) through [onChanged];
/// the check/Confirm lights only for a whole pair and
/// only its tap saves. The key field is obscured and
/// accepts the whole `&api_key=...&user_id=...` line.
class Rule34ManualCredentialsForm extends StatefulWidget {
  const Rule34ManualCredentialsForm({super.key, required this.onChanged});

  final ValueChanged<({String userId, String apiKey})?> onChanged;

  @override
  State<Rule34ManualCredentialsForm> createState() =>
      _Rule34ManualCredentialsFormState();
}

class _Rule34ManualCredentialsFormState
    extends State<Rule34ManualCredentialsForm> {
  final TextEditingController _userId = TextEditingController();
  final TextEditingController _apiKey = TextEditingController();
  bool _showKey = false;

  @override
  void dispose() {
    _userId.dispose();
    _apiKey.dispose();
    super.dispose();
  }

  void _changed() => widget.onChanged(
    rule34ManualCredentials(userId: _userId.text, apiKey: _apiKey.text),
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _userId,
          keyboardType: TextInputType.number,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: context.tr('user_id'),
            helperText: context.tr('Your numeric Rule34 user_id.'),
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) => _changed(),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _apiKey,
          obscureText: !_showKey,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: context.tr('api_key'),
            helperText: context.tr(
              'Your own api_key, or paste the whole '
              '&api_key=...&user_id=... line. It stays on '
              'this device and is sent only to the official '
              'API. Never your account password.',
            ),
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              onPressed: () => setState(() => _showKey = !_showKey),
              icon: Icon(_showKey ? Icons.visibility_off : Icons.visibility),
            ),
          ),
          onChanged: (_) => _changed(),
        ),
      ],
    );
  }
}

/// Saves WebView [cookies] into [target]'s stored headers —
/// and only [target]'s, active or not. The stored row is
/// re-read first so a stale snapshot never resurrects old
/// headers; a deleted target saves nothing (never falls back
/// to the active identity). Returns whether anything saved.
Future<bool> saveCapturedCookiesToIdentity({
  required IdentityClient client,
  required Identity target,
  required List<Cookie> cookies,
  required bool captureAllCookies,
  Set<String> sessionCookieNames = const {},
  String? userAgent,
  Map<String, String> webStorage = const {},
}) async {
  final Identity? stored = await client.storedIdentity(target.id);
  if (stored == null) return false;
  final Map<String, String> headers = Map.of(stored.headers ?? {});
  // Drop cookies the old logic wrongly stored as top-level
  // headers. (Only cookie names are dropped here — never
  // other headers such as the stored API key.)
  final Set<String> captured = cookies.map((cookie) => cookie.name).toSet();
  headers.removeWhere(
    (key, value) => isCloudflareCookie(key) || captured.contains(key),
  );
  final String? merged = mergeCapturedCookies(
    existing: headers[HttpHeaders.cookieHeader],
    captured: cookies,
    captureAllCookies: captureAllCookies,
    replaceNames: sessionCookieNames,
  );
  final String? encodedStorage = encodeCustomHostWebStorageSession(webStorage);
  if (merged == null && encodedStorage == null) return false;
  if (captureAllCookies && userAgent != null && userAgent.isNotEmpty) {
    headers[philomenaBrowserUserAgentHeader] = userAgent;
  }
  if (merged != null) headers[HttpHeaders.cookieHeader] = merged;
  if (encodedStorage != null) {
    headers[customHostWebStorageSessionHeader] = encodedStorage;
  }
  // Await the write: returning (and closing the capture page)
  // before the identity row lands let the availability probe
  // race the save and judge the old headers. `replace` writes
  // this row by id; it does not activate it.
  await client.replace(stored.copyWith(headers: headers));
  // Read back before reporting success: a replace that
  // landed on a conflicting row (or nowhere) must not toast
  // "Website session saved" while Edit account still shows
  // no session connected.
  final Identity? saved = await client.storedIdentity(target.id);
  if (saved == null) return false;
  final Map<String, String> savedHeaders = saved.headers ?? const {};
  if (merged != null && savedHeaders[HttpHeaders.cookieHeader] != merged) {
    return false;
  }
  if (encodedStorage != null &&
      savedHeaders[customHostWebStorageSessionHeader] != encodedStorage) {
    return false;
  }
  // Reconnecting the active identity must refresh Home/pools
  // even when the captured cookies equal the stored ones
  // (identity compares equal, so nothing else rebuilds).
  client.refreshSessionIfActive(target.id);
  return true;
}

/// Saves Rule34 credentials read from Kurosearch Account
/// (§502) into [target]: username becomes the numeric
/// user_id and the api_key goes to its device-only header
/// (sent only to api.rule34.xxx, stripped from base Dio
/// headers). [cookieHeader] remains only for legacy/manual
/// callers; the sign-in captures pass none. Called only from
/// the manual check/Confirm tap. Returns whether the save
/// landed (read back before reporting success).
Future<bool> saveRule34CredentialsToIdentity({
  required IdentityClient client,
  required Identity target,
  required ({String userId, String apiKey}) credentials,
  String? cookieHeader,
  String? userAgent,
}) async {
  final Identity? stored = await client.storedIdentity(target.id);
  if (stored == null) return false;
  final Map<String, String> headers = Map.of(stored.headers ?? {});
  headers.remove(HttpHeaders.authorizationHeader);
  headers[rule34ApiKeyHeader] = credentials.apiKey;
  final String? merged = cookieHeader == null
      ? headers[HttpHeaders.cookieHeader]
      : mergeCapturedCookies(
          existing: headers[HttpHeaders.cookieHeader],
          captured: parseCookieHeader(
            cookieHeader,
          ).entries.map((entry) => Cookie(entry.key, entry.value)),
          captureAllCookies: true,
        );
  if (merged != null) headers[HttpHeaders.cookieHeader] = merged;
  if (userAgent != null && userAgent.isNotEmpty) {
    headers[philomenaBrowserUserAgentHeader] = userAgent;
  }
  await client.replace(
    stored.copyWith(username: credentials.userId, headers: headers),
  );
  final Identity? saved = await client.storedIdentity(target.id);
  if (saved == null ||
      saved.username != credentials.userId ||
      saved.headers?[rule34ApiKeyHeader] != credentials.apiKey) {
    return false;
  }
  client.refreshSessionIfActive(target.id);
  return true;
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

/// URLs whose cookies the capture reads for host: the host
/// itself, its `www.` variant, and the WebView's current URL when
/// it differs.
///
/// The `www.` variant matters: the login page lives there after
/// the redirect, and cookies set host-only for it are invisible to
/// a query for the bare host — a capture that only asked the bare
/// host could sign in and still save nothing (or save the session
/// without its `cf_clearance`).
/// HTTPS upgrade for a capture navigation: only an `http://`
/// URL on the capture host itself (or its www variant) is
/// rewritten, preserving path/query/fragment. Other hosts and
/// schemes pass through untouched.
Uri? httpsCaptureUpgrade(Uri uri, String captureHost) {
  if (uri.scheme != 'http' || uri.host.isEmpty) return null;
  String bare(String host) {
    final String name = host.toLowerCase();
    return name.startsWith('www.') ? name.substring(4) : name;
  }

  if (bare(uri.host) != bare(captureHost)) return null;
  return uri.replace(scheme: 'https');
}

List<String> captureUrlsForHost(String host, {String? currentUrl}) {
  final Uri originUri = Uri.parse(normalizeHostUrl(host));
  final String origin = originUri.scheme == 'http'
      ? originUri.replace(scheme: 'https').toString()
      : originUri.toString();
  // §135: FANBOX's own identity too — without it its
  // capture fell to "any session cookie present", a guest
  // FANBOXSESSID lit the check before sign-in finished,
  // and the saved guest session left Follows locked.
  if (isPixivHost(host) || isBoothHost(host) || isFanboxHost(host)) {
    // Login lives on accounts.pixiv.net, the session is read
    // on www.pixiv.net; harvest both or a signed-in capture
    // can still miss PHPSESSID. Order matters (later entries
    // win on name clash): accounts first, www last, so a
    // duplicate cookie minted for the login host (guest
    // PHPSESSID, its own cf_clearance) never overwrites the
    // www value Dio will actually send to www.pixiv.net.
    // FANBOX, BOOTH and pixivision sign in with the same
    // Pixiv account (Okami 2026-12-11), so their origins
    // harvest into the same jar when the user opens them
    // from Pixiv during this one capture — no separate
    // login for any of them. scopeCaptureHarvest keeps
    // only each service's own session cookie.
    return pixivFamilyCaptureUrls;
  }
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
      !isPixivHost(host) &&
      uri != null &&
      uri.host.isNotEmpty) {
    // Harvest both the apex and its www variant, whichever
    // one the identity uses: a host-only session cookie set
    // on the other variant (FurTrack's identity is www, its
    // login may mint on the apex) is invisible to a query for
    // one origin alone. The identity origin stays last so
    // its cookies win on a name clash and scopeCaptureHarvest
    // treats it as the target.
    final String bare = uri.host.startsWith('www.')
        ? uri.host.substring(4)
        : uri.host;
    final String other = uri.host.startsWith('www.')
        ? 'https://$bare'
        : 'https://www.$bare';
    if (!urls.contains(other)) urls.insert(0, other);
  }
  if (isWildDreamHost(host)) {
    // Sign-in lives on link.wilddream.net and lands on www:
    // harvest both (identity origin last, so its cookies win
    // on a clash), never the mirror or wherever the user
    // navigates next.
    if (!urls.contains('https://link.wilddream.net')) {
      urls.insert(0, 'https://link.wilddream.net');
    }
    return urls;
  }
  if (isEhentaiFamilyHost(host)) {
    // §260: login mints ipb_* on the forum/e-hentai.org,
    // igneous on exhentai.org; harvest all three family
    // origins (identity origin last, wins on clash).
    // scopeCaptureHarvest keeps only the session cookies
    // from non-target origins.
    for (final String url in const [
      'https://forums.e-hentai.org',
      'https://e-hentai.org',
      'https://exhentai.org',
    ]) {
      if (!urls.contains(url)) urls.insert(0, url);
    }
    return urls;
  }
  if (isCustomHostWebsiteSessionHost(host) ||
      isSoFurryHost(host) ||
      isTailspaceHost(host) ||
      isFListHost(host) ||
      isRule34Host(host)) {
    // Cookies only ever come from the source's own host (and
    // its www. variant): an OAuth detour to Google/Discord or
    // a portfolio subdomain must not be harvested. Rule34
    // (§502) signs in only on Kurosearch Account and saves
    // no website cookies at all.
    return urls;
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

/// Scopes a multi-origin cookie harvest to what Dio may send to
/// the target host (the last origin in [harvests], see
/// [captureUrlsForHost]).
///
/// Cloudflare transport cookies (`cf_clearance`, `__cf_bm`, ...)
/// are bound to the exact host that minted them: one harvested
/// from a sibling subdomain (accounts.pixiv.net, www.reddit.com)
/// and replayed to the target (www.pixiv.net, old.reddit.com)
/// fails validation and Cloudflare answers with a fresh bot
/// check, while a guest request with no clearance passes. Only
/// the target origin's transport cookies survive. For Pixiv the
/// accounts origin contributes only the session cookie itself —
/// everything else it set belongs to the login host, not to the
/// www reads Dio makes. Other origins keep their non-transport
/// cookies (a session minted on the apex or a sibling still
/// counts).
List<Cookie> scopeCaptureHarvest(
  List<({String origin, List<Cookie> cookies})> harvests,
) {
  if (harvests.isEmpty) return const [];
  final String targetHost =
      Uri.tryParse(harvests.last.origin)?.host.toLowerCase() ?? '';
  final List<Cookie> scoped = [];
  for (final ({String origin, List<Cookie> cookies}) harvest in harvests) {
    final String originHost =
        Uri.tryParse(harvest.origin)?.host.toLowerCase() ?? '';
    final bool isTarget = originHost == targetHost;
    for (final Cookie cookie in harvest.cookies) {
      // Rule34 legacy scope: only its own cookies could save;
      // §502 sign-in passes no cookie header at all.
      if (isRule34Host(targetHost) && !isRule34Host(originHost)) continue;
      // §260 EH family: forum/sibling origins contribute
      // only the session cookies, never their whole jar.
      if (!isTarget &&
          isEhentaiFamilyHost(targetHost) &&
          !const {
            'ipb_member_id',
            'ipb_pass_hash',
            'igneous',
          }.contains(cookie.name)) {
        continue;
      }
      if (!isTarget && isCloudflareCookie(cookie.name)) continue;
      if (!isTarget && targetHost == 'www.pixiv.net') {
        // Pixiv-family origins contribute only their own
        // session cookie (accounts: PHPSESSID, FANBOX:
        // FANBOXSESSID, BOOTH: its plaza session;
        // pixivision: none) — everything else they set
        // belongs to that service, never to www reads.
        if (!isPixivFamilySessionCookieNameForHost(originHost, cookie.name)) {
          continue;
        }
      }
      scoped.add(cookie);
    }
  }
  return scoped;
}

/// Merges WebView [captured] cookies into the stored `Cookie`
/// header value [existing].
///
/// Later entries win on name clash. When [captureAllCookies] is
/// false only Cloudflare cookies are kept; when true every cookie
/// is kept. Returns the new header value, or null when nothing
/// was captured and nothing was stored.
///
/// The capture is authoritative for Cloudflare cookies and for
/// [replaceNames] (the session cookies): a stored value the
/// WebView did not just capture never survives the merge. Keeping
/// it resurrected the stale stored clearance (and stale session)
/// into a fresh capture that had not earned one yet — the saved
/// session then failed its first browser check.
String? mergeCapturedCookies({
  required String? existing,
  required Iterable<Cookie> captured,
  required bool captureAllCookies,
  Set<String> replaceNames = const {},
}) {
  bool keep(String name) => captureAllCookies || isCloudflareCookie(name);
  final Map<String, String> jar = {};
  // Parse with the shared parser (any ';' spacing): splitting
  // only on '; ' let a stored session cookie survive the
  // authoritative replace when the old header used ';' alone,
  // leaving a duplicate PHPSESSID ahead of the fresh one.
  for (final MapEntry<String, String> entry in parseCookieHeader(
    existing,
  ).entries) {
    if (isCloudflareCookie(entry.key) ||
        replaceNames.contains(entry.key) ||
        // §1329: same-service replace by predicate, plaza
        // by prefix — the old guest suffix must not
        // survive beside the signed reconnect.
        pixivFamilyCaptureReplacesStoredCookie(entry.key, [
          for (final Cookie cookie in captured)
            if (cookie.value.isNotEmpty) cookie.name,
        ])) {
      continue;
    }
    if (keep(entry.key)) jar[entry.key] = entry.value;
  }
  for (final Cookie cookie in captured) {
    if (keep(cookie.name) && cookie.value.isNotEmpty) {
      final String? existing = jar[cookie.name];
      // Normalize only the encoded separator of a signed
      // PHPSESSID; percent-decoding the whole value could
      // corrupt a token containing %XX sequences.
      final String value = cookie.name == 'PHPSESSID'
          ? normalizePixivSessionCookieValue(cookie.value)
          : cookie.value;
      if (cookie.name == 'PHPSESSID' &&
          isSignedPixivSessionCookieValue(existing) &&
          !isSignedPixivSessionCookieValue(value)) {
        continue;
      }
      jar[cookie.name] = value;
    }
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
/// capture harvests the fresh clearance without the user
/// retyping a password, once they tap the lit check button. A failed clear never throws.
Future<void> clearCloudflareCookiesForHost(String host) =>
    clearCaptureCookiesForHost(host, null);

/// Expires capture-jar cookies for [host]: Cloudflare
/// transport when [names] is null, else only [names]
/// (§1451 nhentai token pair). Stored app session
/// untouched; a failed clear never blocks sign-in.
Future<void> clearCaptureCookiesForHost(String host, Set<String>? names) async {
  final WebviewCookieManager cookieManager = WebviewCookieManager();
  for (final String url in captureUrlsForHost(host)) {
    try {
      final List<Cookie> cookies = await cookieManager.getCookies(url);
      final List<Cookie> stale = [];
      for (final Cookie cookie in cookies) {
        if (names == null
            ? !isCloudflareCookie(cookie.name)
            : !names.contains(cookie.name)) {
          continue;
        }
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
/// §1253 amendment: a live `a` + `b` pair also persists (both
/// or neither — a lone `b` is the anonymous login mint). The
/// window can hold a rotated pair while stored reading keeps
/// the stale copy and re-offers sign-in over a saved account.
/// Only a `cf_clearance` or session-pair change persists: `__cf_bm` rotates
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
  final bool livePair =
      (live['a']?.isNotEmpty ?? false) && (live['b']?.isNotEmpty ?? false);
  for (final MapEntry<String, String> entry in live.entries) {
    if (furAffinitySessionCookieNames.contains(entry.key) && !livePair) {
      continue;
    }
    if (jar[entry.key] != entry.value) {
      jar[entry.key] = entry.value;
      if (entry.key == 'cf_clearance' ||
          furAffinitySessionCookieNames.contains(entry.key)) {
        clearanceChanged = true;
      }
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
/// Transport cookies and a complete live `a` + `b` pair are
/// copied (§1253 amendment); a lone `b` never is. Nothing is
/// persisted when the WebView holds no clearance (a challenged or
/// logged-out load) or when nothing changed — and a `__cf_bm`-only
/// rotation never persists (see [mergeFurAffinityWebViewCookies]).
Future<void> syncFurAffinityCloudflareCookiesFromWebView(
  IdentityClient client, {
  String? userAgent,
}) async {
  final Identity identity = client.identity;
  if (!isFurAffinityHost(identity.host)) return;
  final WebviewCookieManager cookieManager = WebviewCookieManager();
  final Map<String, String> live = {};
  for (final String url in captureUrlsForHost(identity.host)) {
    try {
      for (final Cookie cookie in await cookieManager.getCookies(url)) {
        if (cookie.name == 'cf_clearance' ||
            cookie.name == '__cf_bm' ||
            furAffinitySessionCookieNames.contains(cookie.name)) {
          live[cookie.name] = cookie.value;
        }
      }
    } on Object catch (_) {
      // A failed read just skips this URL.
    }
  }
  final Map<String, String> headers = Map.of(identity.headers ?? {});
  bool changed = false;
  if (live.isNotEmpty) {
    final String? merged = mergeFurAffinityWebViewCookies(
      existing: headers[HttpHeaders.cookieHeader],
      live: live,
    );
    if (merged != null) {
      headers[HttpHeaders.cookieHeader] = merged;
      changed = true;
    }
  }
  // The clearance is bound to the byte-exact user agent that
  // solved it: if the WebView's agent drifted from the stored
  // one (a WebView/app update), Dio replaying the clearance
  // under the old agent is challenged again. The live agent is
  // the single source of truth, so it follows the same sync.
  if (userAgent != null &&
      userAgent.isNotEmpty &&
      headers[philomenaBrowserUserAgentHeader] != userAgent) {
    headers[philomenaBrowserUserAgentHeader] = userAgent;
    changed = true;
  }
  if (!changed) return;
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
/// Decodes a JavaScript string result (see [_decodeJavaScriptString]).
String? decodeJavaScriptString(Object? result) =>
    _decodeJavaScriptString(result);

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
