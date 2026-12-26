import 'dart:async';
import 'dart:io';

import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:e1547/account/account.dart';
import 'package:e1547/account/widget/cookie.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Saves cookies captured from a desktop browser window into an
/// identity's headers.
typedef DesktopSessionSaver =
    Future<bool> Function({
      required IdentityClient client,
      required Identity identity,
      required Map<String, String> cookies,
      String? userAgent,
      Map<String, String> webStorage,
      String? pageHtml,
    });

/// The desktop page that captures a website session — the desktop
/// twin of the mobile `CookieCapturePage` flows (see
/// `philomenaWebSessionCapturePage` / `furAffinityWebSessionCapturePage`).
///
/// `webview_flutter` has no Windows or Linux implementation, so the
/// mobile capture page cannot exist on desktop. This page opens the
/// sign-in form in a separate native browser window
/// (`desktop_webview_window`: WebView2 on Windows, WebKitGTK on
/// Linux) instead: the user signs in there for real — the only way
/// past the site's bot checks and the captcha on the login form —
/// and the app reads the window's cookies and saves them into
/// that identity's headers — active or not, exactly like the
/// mobile capture does.
///
/// Saving is always manual, exactly like mobile: the Confirm button
/// stays disabled until the capture is complete (session values,
/// clearance where the site issues one, and a page proving the
/// login), and only tapping it saves, after re-verifying. The
/// page never saves or closes itself, and closing the browser
/// window saves nothing — it can be reopened from this page.
class DesktopSessionCapturePage extends StatefulWidget {
  const DesktopSessionCapturePage({
    super.key,
    required this.identity,
    this.signInPath,
    this.signInUrl,
    required this.sessionCookieNames,
    required this.instructions,
    required this.notSignedInMessage,
    required this.saveSession,
    this.expectedUsername,
    this.pixivFamilyService = 'pixiv',
  }) : assert(
         (signInPath == null) != (signInUrl == null),
         'Give exactly one of signInPath / signInUrl',
       );

  final Identity identity;

  /// Path of the sign-in page on the identity's own host (e.g.
  /// `/sessions/new`). Null when [signInUrl] is given.
  final String? signInPath;

  /// Absolute sign-in URL, for sites whose login lives on a
  /// different host than the identity (Pixiv: accounts.pixiv.net;
  /// appending `/login` to www.pixiv.net is a 404).
  final String? signInUrl;

  /// Cookie names that prove a session exists (e.g. the Philomena
  /// session cookies, or FurAffinity's `a` + `b`).
  final Set<String> sessionCookieNames;

  /// Instructions shown while the browser window is open.
  final String instructions;

  /// Message shown when Save is tapped before signing in.
  final String notSignedInMessage;

  /// Saves the captured cookies into the identity's headers.
  final DesktopSessionSaver saveSession;

  /// Username the signed-in page should name (Custom Host
  /// website sessions).
  final String? expectedUsername;

  /// Pixiv-family service this capture signs in on
  /// ('pixiv'/'fanbox'/'booth'): own link, own session.
  final String pixivFamilyService;

  @override
  State<DesktopSessionCapturePage> createState() =>
      _DesktopSessionCapturePageState();
}

/// The desktop capture page for a Philomena host (Derpibooru,
/// Tantabus, Furbooru, Ponybooru): sign-in at `/sessions/new` with
/// email + password.
class PhilomenaDesktopSessionCapturePage extends DesktopSessionCapturePage {
  const PhilomenaDesktopSessionCapturePage({super.key, required super.identity})
    : super(
        signInPath: '/sessions/new',
        sessionCookieNames: philomenaSessionCookieNames,
        instructions:
            'Sign in with your email and password in the '
            'browser window that just opened (solve the bot '
            'check if it appears) and tick "Remember me" so '
            'the session lasts. When the Confirm button lights up, '
            'tap it to save the session.',
        notSignedInMessage:
            'No website session found yet — sign in on the website '
            'first (tick "Remember me"), then tap Confirm.',
        saveSession: savePhilomenaDesktopWebSession,
      );
}

/// The desktop capture page for FurAffinity: sign-in at `/login/`
/// with username + password. FurAffinity is login-only, so the
/// session (`a` + `b` cookies) is the whole login.
class FurAffinityDesktopSessionCapturePage extends DesktopSessionCapturePage {
  const FurAffinityDesktopSessionCapturePage({
    super.key,
    required super.identity,
  }) : super(
         signInPath: '/login/',
         sessionCookieNames: furAffinitySessionCookieNames,
         instructions:
             'Sign in with your username and password in the '
             'browser window that just opened (solve the bot '
             'check if it appears) and tick "Remember me" so '
             'the session lasts. When the Confirm button lights up, '
             'tap it to save the session.',
         notSignedInMessage:
             'No website session found yet — sign in on the website '
             'first (tick "Remember me"), then tap Confirm.',
         saveSession: saveFurAffinityDesktopWebSession,
       );
}

/// The desktop capture page for one Pixiv-family service:
/// each has its OWN sign-in link (Okami 2026-12-11) —
/// FANBOX starts on fanbox.cc, BOOTH on booth.pm, Pixiv on
/// accounts.pixiv.net. Same Pixiv account, distinct session.
class PixivDesktopSessionCapturePage extends DesktopSessionCapturePage {
  PixivDesktopSessionCapturePage({
    super.key,
    required super.identity,
    String service = 'pixiv',
  }) : super(
         signInUrl: switch (service) {
           'fanbox' => fanboxHomeUrl,
           'booth' => boothHomeUrl,
           _ => pixivLoginUrl,
         },
         // §137: replace only this service's session.
         sessionCookieNames: pixivFamilyServiceSessionCookieNames(service),
         pixivFamilyService: service,
         instructions: switch (service) {
           'fanbox' =>
             'Sign in on FANBOX itself in the browser window '
                 'that just opened, with your Pixiv account '
                 '(same account, distinct session — signing '
                 'in on Pixiv alone does not sign you in on '
                 'FANBOX). When the Confirm button lights up, '
                 'tap it to save the FANBOX session.',
           'booth' =>
             'Sign in on BOOTH itself in the browser window '
                 'that just opened, with your Pixiv account '
                 '(same account, distinct session — signing '
                 'in on Pixiv alone does not sign you in on '
                 'BOOTH). When the Confirm button lights up, '
                 'tap it to save the BOOTH session.',
           _ =>
             'Sign in with your Pixiv account in the browser '
                 'window that just opened (solve the bot check '
                 'if it appears). FANBOX and BOOTH each have '
                 'their own website-session link in Edit '
                 'account. When the Confirm button lights up, '
                 'tap it to save the session.',
         },
         notSignedInMessage:
             'No website session found yet — sign in on the '
             'website first, then tap Confirm.',
         saveSession: savePixivDesktopWebSession,
       );
}

/// The desktop capture page for Reddit: sign-in on the website,
/// session is the `reddit_session` cookie (with `token_v2`).
/// Guest browsing needs none where Reddit serves guest JSON.
class RedditDesktopSessionCapturePage extends DesktopSessionCapturePage {
  const RedditDesktopSessionCapturePage({super.key, required super.identity})
    : super(
        signInPath: '/login/',
        sessionCookieNames: redditSessionCookieNames,
        instructions:
            'Sign in with your Reddit account in the browser '
            'window that just opened (solve the bot check if it '
            'appears). When the Confirm button lights up, tap it '
            'to save the session.',
        notSignedInMessage:
            'No website session found yet — sign in on the '
            'website first, then tap Confirm.',
        saveSession: saveRedditDesktopWebSession,
      );
}

/// The desktop capture page for WildDream: §504 starts on
/// the www home (cold wdlogin answers 500), tap Log in or
/// Register there; guest browsing needs none, the session
/// unlocks favorites. Confirm stays opaque until the
/// signed-in nav proves the login, saving is manual.
class WildDreamDesktopSessionCapturePage extends DesktopSessionCapturePage {
  WildDreamDesktopSessionCapturePage({super.key, required super.identity})
    : super(
        signInUrl: wildDreamHomeUrl,
        sessionCookieNames: const {},
        instructions:
            'Tap Log in or Register on WildDream itself in the '
            'browser window that just opened and sign in there. '
            'When the Confirm button lights '
            'up, tap it to save the session. Nothing is saved '
            'automatically.',
        notSignedInMessage:
            'No WildDream website session found yet — sign in '
            'on the website first, then tap Confirm.',
        saveSession: saveCustomHostDesktopWebSession,
        expectedUsername: identity.username,
      );
}

/// The desktop capture page for a manually added Custom Host
/// with an optional website session. Sign-in starts on the
/// site's home page (login paths are not guessed); the user
/// taps the site's own sign-in there.
class CustomHostDesktopSessionCapturePage extends DesktopSessionCapturePage {
  CustomHostDesktopSessionCapturePage({super.key, required super.identity})
    : super(
        // §278: declared login page of a JSON gallery with likes.
        signInUrl:
            (JsonGallerySpecs.instance.forHost(identity.host)?.loginUrl ?? '')
                .isNotEmpty
            ? JsonGallerySpecs.instance.forHost(identity.host)!.loginUrl
            : null,
        signInPath:
            (JsonGallerySpecs.instance.forHost(identity.host)?.loginUrl ?? '')
                .isEmpty
            ? '/'
            : null,
        sessionCookieNames: const {},
        instructions: isFurTrackHost(identity.host)
            ? 'Tap the profile icon at the top right of '
                  'FurTrack and choose Log In. When the Confirm '
                  'button lights up, tap it to save the session. '
                  'Nothing is saved automatically.'
            : 'Sign in on the website in the browser window '
                  'that just opened (solve the bot check if it '
                  'appears). When the Confirm button lights up, '
                  'tap it to save the session. Nothing is saved '
                  'automatically.',
        notSignedInMessage:
            'No website session found yet — sign in on the '
            'website first, then tap Confirm.',
        saveSession: saveCustomHostDesktopWebSession,
        expectedUsername: identity.username,
      );
}

/// Desktop Tailspace capture: personal feed proves the login;
/// Confirm stays opaque until ready and saving is manual.
class TailspaceDesktopSessionCapturePage extends DesktopSessionCapturePage {
  TailspaceDesktopSessionCapturePage({super.key, required super.identity})
    : super(
        signInUrl: 'https://tailspace.com/browse-feed',
        sessionCookieNames: const {},
        instructions:
            'Sign in on Tailspace itself in the browser window '
            'that just opened. When the Confirm button lights '
            'up, tap it to save the session. Nothing is saved '
            'automatically.',
        notSignedInMessage:
            'No Tailspace website session found yet — sign in '
            'on Tailspace first, then tap Confirm.',
        saveSession: saveCustomHostDesktopWebSession,
        expectedUsername: identity.username,
      );
}

/// Desktop Rule34 capture (§686/§687): Kurosearch Account
/// opens in the window; never rule34.xxx or the demo.
/// Confirm lights on the complete API pair.
class Rule34DesktopSessionCapturePage extends DesktopSessionCapturePage {
  const Rule34DesktopSessionCapturePage({super.key, required super.identity})
    : super(
        signInUrl: rule34LoginUrl,
        sessionCookieNames: const {},
        instructions:
            'Open Kurosearch Account in the browser window '
            'that just opened and save your user_id + '
            'api_key there, or enter the pair manually '
            'below. Favourites stay local in the app, like '
            'Kurosearch. Nothing is saved automatically.',
        notSignedInMessage:
            'No complete pair found on Kurosearch Account '
            'yet — save it there, then tap Confirm. Or '
            'enter user_id + api_key manually below.',
        saveSession: saveRule34DesktopWebSession,
      );
}

/// §969: the session confirmador lives in the app. The login
/// surface is still the native window §853 (no inline desktop
/// WebView dependency without Okami's §927 decision), but
/// readiness, the opaque check and the manual save tap are
/// this in-app bar: opaque until a session is detected, and
/// nothing saves until Okami taps Confirm here (or the same
/// pill in the window).
class DesktopSessionConfirmBar extends StatelessWidget {
  const DesktopSessionConfirmBar({
    super.key,
    required this.ready,
    required this.saving,
    required this.onConfirm,
    required this.onCancel,
    required this.onShowSignIn,
  });

  final bool ready;
  final bool saving;
  final VoidCallback? onConfirm;
  final VoidCallback? onCancel;
  final VoidCallback? onShowSignIn;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(28),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            Icon(
              ready ? Icons.check_circle : Icons.hourglass_top,
              color: ready ? colors.primary : colors.onSurfaceVariant,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                ready
                    ? context.tr('Session detected')
                    : context.tr('Sign in here, then confirm'),
              ),
            ),
            if (onShowSignIn != null)
              TextButton(
                onPressed: onShowSignIn,
                child: Text(context.tr('Reopen sign-in window')),
              ),
            TextButton(onPressed: onCancel, child: Text(context.tr('Cancel'))),
            const SizedBox(width: 8),
            Opacity(
              opacity: ready && !saving ? 1 : 0.35,
              child: FilledButton.icon(
                onPressed: ready && !saving ? onConfirm : null,
                icon: const Icon(Icons.check),
                label: Text(saving ? 'Saving…' : context.tr('Confirm session')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DesktopSessionCapturePageState extends State<DesktopSessionCapturePage> {
  Webview? _webview;
  Timer? _poll;
  bool _creating = true;
  bool _saving = false;
  bool _done = false;
  bool _browserClosed = false;

  // §853: Back/Confirm bar inside the sign-in window
  // itself; Confirm there is the same manual tap.
  DesktopCaptureBar? _captureBar;

  // §845: the capture left for an external identity
  // provider (Google/Apple/…) at least once; landing
  // back on the source with its session cookie is the
  // return proof (see customHostCaptureSessionReady).
  bool _sawExternalAuth = false;

  // §845: one refresh at a time, like mobile
  // (_refreshingReadiness) and Streaming desktop
  // (_checking) — overlapping polls could overwrite a
  // fresh signed-in snapshot with a stale auth-page one.
  bool _refreshing = false;

  // §681: manual Rule34 pair typed in the app when
  // Kurosearch Account does not show it in the window.
  ({String userId, String apiKey})? _rule34ManualCredentials;
  bool _rule34ManualOpen = false;

  bool get _confirmReady => _signedIn || _rule34ManualCredentials != null;
  String? _error;
  Map<String, String> _cookies = {};
  String? _userAgent;

  /// Last polled page HTML and URL: the session proof is the
  /// page naming the signed-in user, exactly like mobile.
  String? _pageHtml;
  String? _pageUrl;
  Map<String, String> _webStorage = const {};

  // Reddit: whether the window already detoured to
  // old.reddit.com to mint `reddit_session` (see
  // [redditCaptureNeedsOldReddit]).
  bool _redditOldRedirected = false;

  String get _host => linkToDisplay(widget.identity.host);

  String get _signInUrl =>
      widget.signInUrl ??
      '${normalizeHostUrl(widget.identity.host)}${widget.signInPath}';

  /// Whether the polled capture is complete enough to enable
  /// Save: the same readiness proof as the mobile check button
  /// (session values, clearance where the site issues one, and a
  /// page proving the login). Cookie presence alone proves
  /// nothing — the jar keeps the old session on purpose.
  bool get _signedIn {
    final String? html = _pageHtml;
    if (html == null) return false;
    if (isFurAffinityHost(widget.identity.host)) {
      return furAffinityCaptureSessionReady(cookies: _cookies, pageHtml: html);
    }
    if (isPixivHost(widget.identity.host) ||
        isBoothHost(widget.identity.host)) {
      return pixivFamilyServiceCaptureReady(
        service: widget.pixivFamilyService,
        cookies: _cookies,
        pageHtml: html,
        pageUrl: _pageUrl,
      );
    }
    if (isRedditHost(widget.identity.host)) {
      return redditCaptureSessionReady(
        cookies: _cookies,
        pageHtml: html,
        pageUrl: _pageUrl,
      );
    }
    if (isPhilomenaHost(widget.identity.host)) {
      return philomenaCaptureSessionReady(
        cookies: _cookies,
        pageHtml: html,
        pageUrl: _pageUrl,
      );
    }
    if (isRule34Host(widget.identity.host)) {
      return rule34CaptureSessionReady(pageHtml: html, pageUrl: _pageUrl);
    }
    if (isWildDreamHost(widget.identity.host)) {
      return wildDreamCaptureSessionReady(
        cookies: _cookies,
        pageHtml: html,
        pageUrl: _pageUrl,
      );
    }
    if (isCustomHostWebsiteSessionHost(widget.identity.host) ||
        isFListHost(widget.identity.host) ||
        isTailspaceHost(widget.identity.host) ||
        isSoFurryHost(widget.identity.host) ||
        isDanbooruUploadHost(widget.identity.host) ||
        // §703: §701 manual-proof presets (MangaDex token
        // lives in Web Storage; see mobile capture).
        isNewgroundsHost(widget.identity.host) ||
        isPawpalzHost(widget.identity.host) ||
        isHanimeHost(widget.identity.host) ||
        isSheezyHost(widget.identity.host) ||
        isTumblrHost(widget.identity.host) ||
        isMangaDexHost(widget.identity.host) ||
        isToonkotsuHost(widget.identity.host) ||
        isPicartoHost(widget.identity.host) ||
        isItakuHost(widget.identity.host) ||
        isPawchiveHost(widget.identity.host) ||
        // §1037: manga web-session presets (mobile
        // capture twin); Confirm never lit signed in.
        isMyGalleryHost(widget.identity.host) ||
        isNhentaiHost(widget.identity.host) ||
        isTmoHentaiHost(widget.identity.host) ||
        isComixHost(widget.identity.host) ||
        isBatCaveHost(widget.identity.host)) {
      return customHostCaptureSessionReady(
        cookies: _cookies,
        pageHtml: html,
        pageUrl: _pageUrl,
        expectedUsername: widget.expectedUsername,
        webStorage: _webStorage,
        host: widget.identity.host,
        // §845: desktop never told the proof about the
        // Google/Apple round-trip, so a returned session
        // whose SPA markers had not settled (ToonKotsu)
        // never lit Confirm. Mobile passes this (§745).
        returnedFromExternalAuth: _sawExternalAuth,
      );
    }
    return widget.sessionCookieNames.any(
      (name) => (_cookies[name] ?? '').isNotEmpty,
    );
  }

  @override
  void initState() {
    super.initState();
    unawaited(_openBrowser());
  }

  Future<void> _openBrowser() async {
    final ThemeData theme = Theme.of(context);
    setState(() {
      _creating = true;
      _browserClosed = false;
      _error = null;
    });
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
          title: 'FluffyHoofs — Sign in on $_host',
          brightness: theme.brightness,
          windows: WindowsWebviewOptions(
            userDataFolder: await philomenaDesktopWebView2UserDataFolder(),
          ),
        ),
      );
      _webview = webview;
      webview.onClose.then((_) {
        unawaited(_onBrowserClosed());
      });
      // §703: popup ads never replace the sign-in window
      // (same host guard as the mobile capture).
      await webview.setOnUrlRequestCallback((String url) {
        final Uri? uri = Uri.tryParse(url);
        if (uri == null) return false;
        if (captureExternalAuthHost(widget.identity.host, uri)) {
          _sawExternalAuth = true;
        }
        return captureHostNavigationAllowed(widget.identity.host, uri);
      });
      _captureBar = DesktopCaptureBar(
        onConfirm: () {
          if (_confirmReady && !_saving) {
            unawaited(_save());
          } else {
            bringFluffyHoofsToFront();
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
    if (webview == null || _done || _refreshing) return;
    _refreshing = true;
    try {
      String? pageUrl = _pageUrl;
      try {
        pageUrl = webview.navigationState.value.url ?? pageUrl;
      } on Object catch (_) {
        // Keep the last known URL.
      }
      // §845: on the provider's own page (Google
      // «Redirigiendo», account chooser…) there is
      // nothing to prove and probing it only overwrites
      // the source snapshot with auth-page text/storage.
      // Mark the round-trip and wait for the return.
      final Uri? currentUri = Uri.tryParse(pageUrl ?? '');
      if (currentUri != null &&
          captureExternalAuthHost(widget.identity.host, currentUri)) {
        _sawExternalAuth = true;
        _pageUrl = pageUrl;
        // §853: on the provider page Confirm stays
        // opaque in the window bar too.
        unawaited(_captureBar?.setReady(webview, false));
        return;
      }
      final List<WebviewCookie> all = await webview.getAllCookies();
      final Map<String, String> cookies = selectDesktopSessionCookies(
        all,
        identityHost: widget.identity.host,
      );
      String? agent = _userAgent;
      agent ??= await _readUserAgent(webview);
      String? pageHtml;
      if (_usesWebStorageProof) {
        final probe = await _readCaptureProbe(webview);
        if (probe != null) {
          pageHtml = probe.pageHtml;
          _webStorage = probe.webStorage;
        }
      }
      pageHtml ??= await _readPageHtml(webview) ?? _pageHtml;
      if (!mounted) return;
      if (isRedditHost(widget.identity.host) &&
          !_redditOldRedirected &&
          pageHtml != null &&
          redditCaptureNeedsOldReddit(
            presentCookieNames: cookies.keys,
            pageHtml: pageHtml,
          )) {
        _redditOldRedirected = true;
        await webview.launch('https://old.reddit.com/');
      }
      final bool wasSignedIn = _signedIn;
      final bool changed =
          agent != _userAgent || !_mapsEqual(cookies, _cookies);
      _pageHtml = pageHtml;
      _pageUrl = pageUrl;
      if (changed || _signedIn != wasSignedIn) {
        setState(() {
          _cookies = cookies;
          _userAgent = agent;
        });
      }
      // §853: keep the window bar's Confirm in step;
      // first ready also raises the app window once.
      unawaited(_captureBar?.setReady(webview, _confirmReady));
    } on Object catch (_) {
      // The window closed between calls; its onClose handler deals
      // with that. Anything else is a transient read failure: the
      // next poll retries.
    } finally {
      _refreshing = false;
    }
  }

  bool get _usesWebStorageProof =>
      isCustomHostWebsiteSessionHost(widget.identity.host) ||
      isFListHost(widget.identity.host) ||
      isTailspaceHost(widget.identity.host) ||
      isSoFurryHost(widget.identity.host) ||
      isDanbooruUploadHost(widget.identity.host) ||
      // §703: see the readiness branch above.
      isNewgroundsHost(widget.identity.host) ||
      isPawpalzHost(widget.identity.host) ||
      isHanimeHost(widget.identity.host) ||
      isSheezyHost(widget.identity.host) ||
      isTumblrHost(widget.identity.host) ||
      isMangaDexHost(widget.identity.host) ||
      isToonkotsuHost(widget.identity.host) ||
      // §819: Picarto/Itaku/Pawchive joined the
      // readiness branch in §766 but not this probe
      // list, so their page was read as outerHTML:
      // the SPA's hidden login modal (password field
      // + Log in text in script/DOM) vetoed the
      // signed-in proof and the check stayed opaque
      // with the session visible (Okami 2026-12-20
      // 15:24 CST, Picarto avatar + bell). Visible
      // text + hrefs probe like their §701 sisters.
      isPicartoHost(widget.identity.host) ||
      isItakuHost(widget.identity.host) ||
      isPawchiveHost(widget.identity.host) ||
      // §1037: see the readiness branch above.
      isMyGalleryHost(widget.identity.host) ||
      isNhentaiHost(widget.identity.host) ||
      isTmoHentaiHost(widget.identity.host) ||
      isComixHost(widget.identity.host) ||
      isBatCaveHost(widget.identity.host);

  Future<({String pageHtml, Map<String, String> webStorage})?>
  _readCaptureProbe(Webview webview) async {
    try {
      final Object? result = await webview.evaluateJavaScript(
        customHostCaptureProbeScript,
      );
      if (result == null) return null;
      final probe = parseCustomHostCaptureProbe(
        result is String ? decodeJavaScriptString(result) : result,
      );
      return probe.pageHtml.isEmpty && probe.webStorage.isEmpty ? null : probe;
    } on Object catch (_) {
      return null;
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

  Future<String?> _readPageHtml(Webview webview) async {
    try {
      // Pixiv family: same small marker probe as mobile —
      // outerHTML serializes the FANBOX isLoggedIn meta
      // marker with &quot; quotes.
      if (isRule34Host(widget.identity.host)) {
        // §686/§687: probe only Kurosearch pages.
        final Uri? uri = Uri.tryParse(_pageUrl ?? '');
        if (uri != null && !isRule34CapturePageUrl(uri)) return null;
        // §254: same credential probe as mobile.
        final Object? probe = await webview.evaluateJavaScript(
          rule34CaptureProbeScript,
        );
        final String? text = probe is String
            ? decodeJavaScriptString(probe)?.trim()
            : null;
        if (text != null && text.isNotEmpty) return text;
      }
      if (isPixivHost(widget.identity.host) ||
          isBoothHost(widget.identity.host)) {
        final Object? probe = await webview.evaluateJavaScript(
          pixivFamilyCaptureProbeScript,
        );
        final String? text = probe is String
            ? decodeJavaScriptString(probe)?.trim()
            : null;
        if (text != null && text.isNotEmpty) return text;
      }
      final Object? result = await webview.evaluateJavaScript(
        'document.documentElement.outerHTML',
      );
      final String? html = result is String ? result.trim() : null;
      return html == null || html.isEmpty ? null : html;
    } on Object catch (_) {
      return null;
    }
  }

  Future<void> _save() async {
    if (_saving || _done) return;
    setState(() => _saving = true);
    // §681: manual pair validates against the official
    // API, then saves on this Confirm tap only.
    final ({String userId, String apiKey})? manual = _rule34ManualCredentials;
    if (manual != null && isRule34Host(widget.identity.host)) {
      final String? problem = await validateRule34Credentials(manual);
      if (!mounted) return;
      if (problem != null) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.tr(problem))));
        return;
      }
      await _refreshCookies();
      if (!mounted) return;
      final IdentityClient client = context.read<IdentityClient>();
      final bool saved = await saveRule34CredentialsToIdentity(
        client: client,
        target: widget.identity,
        credentials: manual,
        userAgent: _userAgent,
      );
      if (!mounted) return;
      if (!saved) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr(widget.notSignedInMessage))),
        );
        return;
      }
      _done = true;
      await _closeBrowser();
      if (!mounted) return;
      Navigator.of(context).pop(true);
      return;
    }
    await _refreshCookies();
    if (!mounted) return;
    if (!_signedIn) {
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(widget.notSignedInMessage)));
      return;
    }
    final IdentityClient client = context.read<IdentityClient>();
    try {
      await widget.saveSession(
        client: client,
        identity: widget.identity,
        cookies: _cookies,
        userAgent: _userAgent,
        webStorage: _usesWebStorageProof ? _webStorage : const {},
        pageHtml: _pageHtml,
      );
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not save the session: ${redactError(e)}'),
        ),
      );
      return;
    }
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

  /// The user closed the browser window directly. Nothing is
  /// saved and this page stays open: saving is manual only, so
  /// the window can be reopened and Save tapped when it lights
  /// up. (This used to save the last snapshot and close itself —
  /// the desktop twin of the mobile auto-save.)
  Future<void> _onBrowserClosed() async {
    if (_done) return;
    _poll?.cancel();
    _poll = null;
    _webview = null;
    if (!mounted) return;
    setState(() => _browserClosed = true);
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
        leading: const PageCloseButton(),
        title: Text('Sign in on $_host'),
      ),
      // §604: Confirm rests above the playback bar.
      body: PlaybackBodyPadding(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: _creating
              ? const Center(child: CircularProgressIndicator())
              : _error != null
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _error!,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 16),
                    OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      child: Text(context.tr('Close')),
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      widget.instructions,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      context.tr(
                        'Confirm here in FluffyHoofs when the check lights up. Nothing is saved until you tap Confirm.',
                      ),
                      style: Theme.of(context).textTheme.bodySmall,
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
                                ? 'Signed in — tap Confirm to keep the session'
                                // §527: a blank Kurosearch page
                                // says so instead of sitting
                                // at "Not signed in".
                                : isRule34Host(widget.identity.host) &&
                                      rule34CaptureNeedsFallback(
                                        pageHtml: _pageHtml,
                                        pageUrl: _pageUrl,
                                      )
                                ? 'Kurosearch Account did not '
                                      'load — reload it in the '
                                      'browser window, or enter '
                                      'user_id + api_key manually '
                                      'below. Nothing was saved.'
                                : 'Not signed in yet',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),
                      ],
                    ),
                    if (isRule34Host(widget.identity.host)) ...[
                      const SizedBox(height: 12),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () => setState(
                            () => _rule34ManualOpen = !_rule34ManualOpen,
                          ),
                          icon: Icon(
                            _rule34ManualOpen
                                ? Icons.expand_less
                                : Icons.keyboard_outlined,
                          ),
                          label: Text(
                            context.tr('Enter user_id + api_key manually'),
                          ),
                        ),
                      ),
                      if (_rule34ManualOpen ||
                          rule34CaptureNeedsFallback(
                            pageHtml: _pageHtml,
                            pageUrl: _pageUrl,
                          ))
                        Rule34ManualCredentialsForm(
                          onChanged: (pair) {
                            if (pair != _rule34ManualCredentials && mounted) {
                              setState(() => _rule34ManualCredentials = pair);
                            }
                          },
                        ),
                    ],
                    const SizedBox(height: 24),
                    if (_browserClosed) ...[
                      Text(
                        context.tr(
                          'The browser window was closed without saving. Reopen it, finish signing in, and tap Confirm when it lights up.',
                        ),
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: _saving
                            ? null
                            : () => unawaited(_openBrowser()),
                        child: Text(context.tr('Reopen sign-in window')),
                      ),
                      const SizedBox(height: 8),
                    ],
                    const Spacer(),
                    // §969: confirmador inside the app, opaque
                    // until detected, save only on the tap.
                    DesktopSessionConfirmBar(
                      ready: _confirmReady,
                      saving: _saving,
                      onConfirm: _save,
                      onCancel: _saving ? null : _cancel,
                      onShowSignIn: _browserClosed
                          ? () => unawaited(_openBrowser())
                          : null,
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// Picks one value per cookie name from a desktop browser
/// window's whole jar for [identityHost].
///
/// The jar holds duplicates across domains/paths (Pixiv:
/// accounts.pixiv.net mints its own guest `PHPSESSID` and
/// `cf_clearance` next to the www ones Dio will send). Letting
/// jar order decide saved whichever came last. Prefer, in
/// order: a signed Pixiv session over a guest mint, then the
/// cookie scoped to the identity's exact host, then a parent
/// domain cookie, then another subdomain's; ties keep the
/// later entry. `PHPSESSID` values are normalized (encoded
/// separator only, see [normalizePixivSessionCookieValue]).
Map<String, String> selectDesktopSessionCookies(
  Iterable<WebviewCookie> cookies, {
  required String identityHost,
}) {
  final String host = _normalizedHost(identityHost);
  final String exactHost = _exactHostName(identityHost);
  final Map<String, String> selected = {};
  final Map<String, int> scores = {};
  for (final WebviewCookie cookie in cookies) {
    if (!_cookieBelongsToHost(cookie.domain, host)) {
      // Pixiv family (Okami 2026-12-11): FANBOX/BOOTH sign
      // in with the Pixiv account and mint their own session
      // cookie on their own domain; harvest only that name
      // into the shared jar.
      final String domain = cookie.domain.startsWith('.')
          ? cookie.domain.substring(1).toLowerCase()
          : cookie.domain.toLowerCase();
      if (!isPixivFamilyHost(host) ||
          !pixivFamilySessionCookieNamesForHost(domain).contains(cookie.name)) {
        continue;
      }
    }
    if (cookie.value.isEmpty) continue;
    final String value = cookie.name == 'PHPSESSID'
        ? normalizePixivSessionCookieValue(cookie.value)
        : cookie.value;
    final String domain = cookie.domain.startsWith('.')
        ? cookie.domain.substring(1).toLowerCase()
        : cookie.domain.toLowerCase();
    // Cloudflare transport cookies are bound to the exact host
    // that minted them: a sibling subdomain's clearance
    // (accounts.pixiv.net) replayed to the identity host
    // (www.pixiv.net) fails validation and earns a fresh bot
    // check, while no clearance at all passes as guest. Only
    // exact-host or parent-domain transport cookies may save
    // (mobile twin: scopeCaptureHarvest).
    if (isCloudflareCookie(cookie.name) &&
        domain != exactHost &&
        !exactHost.endsWith('.$domain')) {
      continue;
    }
    int score = 0;
    if (domain == exactHost) {
      score += 30;
    } else if (exactHost.endsWith('.$domain')) {
      score += 20;
    } else if (domain.endsWith('.$host')) {
      score += 10;
    }
    if (cookie.name == 'PHPSESSID' && isSignedPixivSessionCookieValue(value)) {
      score += 100;
    }
    if (score >= (scores[cookie.name] ?? -1)) {
      scores[cookie.name] = score;
      selected[cookie.name] = value;
    }
  }
  return selected;
}

String _exactHostName(String host) {
  final Uri? uri = Uri.tryParse(host.trim().toLowerCase());
  if (uri != null && uri.host.isNotEmpty) return uri.host;
  return host.trim().toLowerCase().split('/').first;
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
Future<bool> saveDesktopWebSession({
  required IdentityClient client,
  required Identity identity,
  required Map<String, String> cookies,
  required Set<String> sessionCookieNames,
  String? userAgent,
  Map<String, String> webStorage = const {},
  String? pageHtml,
}) async {
  // Re-read the stored row: the snapshot may predate other
  // edits, and a deleted identity saves nothing.
  final Identity? stored = await client.storedIdentity(identity.id);
  if (stored == null) return false;
  final Map<String, String> headers = Map.of(stored.headers ?? {});
  final Set<String> captured = cookies.keys.toSet();
  headers.removeWhere(
    (key, value) => isCloudflareCookie(key) || captured.contains(key),
  );
  final Map<String, String> jar =
      parseCookieHeader(headers[HttpHeaders.cookieHeader])..removeWhere(
        (name, value) =>
            isCloudflareCookie(name) || sessionCookieNames.contains(name),
      );
  jar.addAll({
    for (final MapEntry<String, String> entry in cookies.entries)
      if (entry.value.isNotEmpty)
        entry.key: entry.key == 'PHPSESSID'
            ? normalizePixivSessionCookieValue(entry.value)
            : entry.value,
  });
  final String? encodedStorage = encodeCustomHostWebStorageSession(webStorage);
  if (jar.isEmpty && encodedStorage == null) return false;
  if (userAgent != null && userAgent.isNotEmpty) {
    headers[philomenaBrowserUserAgentHeader] = userAgent;
  }
  if (jar.isNotEmpty) {
    headers[HttpHeaders.cookieHeader] = jar.entries
        .map((entry) => '${entry.key}=${entry.value}')
        .join('; ');
  }
  if (encodedStorage != null) {
    headers[customHostWebStorageSessionHeader] = encodedStorage;
  }
  await client.replace(stored.copyWith(headers: headers));
  client.refreshSessionIfActive(identity.id);
  // FurAffinity needs BOTH `a` and `b` (a lone `b` is the
  // anonymous mint on the login form — see
  // [furAffinityCaptureHasSession]); other hosts keep the
  // any-cookie check.
  if (isFurAffinityHost(identity.host)) {
    return furAffinityCaptureHasSession(cookies.keys);
  }
  if (isPixivHost(identity.host) || isBoothHost(identity.host)) {
    return isSignedPixivSessionCookieValue(cookies['PHPSESSID']);
  }
  if (isRedditHost(identity.host)) {
    return redditCaptureHasSession(cookies.keys);
  }
  if (isCustomHostWebsiteSessionHost(identity.host) ||
      isFListHost(identity.host) ||
      isTailspaceHost(identity.host) ||
      isWildDreamHost(identity.host) ||
      isSoFurryHost(identity.host)) {
    return cookies.isNotEmpty || encodedStorage != null;
  }
  return sessionCookieNames.any(cookies.containsKey);
}

/// Saves a Philomena website session captured from a desktop
/// browser window (see [saveDesktopWebSession]).
Future<bool> savePhilomenaDesktopWebSession({
  required IdentityClient client,
  required Identity identity,
  required Map<String, String> cookies,
  String? userAgent,
  Map<String, String> webStorage = const {},
  String? pageHtml,
}) => saveDesktopWebSession(
  client: client,
  identity: identity,
  cookies: cookies,
  sessionCookieNames: philomenaSessionCookieNames,
  userAgent: userAgent,
  webStorage: webStorage,
);

/// Saves a FurAffinity website session captured from a desktop
/// browser window (see [saveDesktopWebSession]): the `a` + `b`
/// cookies are the whole login.
Future<bool> saveFurAffinityDesktopWebSession({
  required IdentityClient client,
  required Identity identity,
  required Map<String, String> cookies,
  String? userAgent,
  Map<String, String> webStorage = const {},
  String? pageHtml,
}) => saveDesktopWebSession(
  client: client,
  identity: identity,
  cookies: cookies,
  sessionCookieNames: furAffinitySessionCookieNames,
  userAgent: userAgent,
  webStorage: webStorage,
);

/// Saves a Pixiv website session captured from a desktop
/// browser window (see [saveDesktopWebSession]).
Future<bool> savePixivDesktopWebSession({
  required IdentityClient client,
  required Identity identity,
  required Map<String, String> cookies,
  String? userAgent,
  Map<String, String> webStorage = const {},
  String? pageHtml,
}) => saveDesktopWebSession(
  client: client,
  identity: identity,
  cookies: cookies,
  sessionCookieNames: pixivFamilySessionCookieNames,
  userAgent: userAgent,
  webStorage: webStorage,
);

/// Saves a Reddit website session captured from a desktop
/// browser window (see [saveDesktopWebSession]).
Future<bool> saveRedditDesktopWebSession({
  required IdentityClient client,
  required Identity identity,
  required Map<String, String> cookies,
  String? userAgent,
  Map<String, String> webStorage = const {},
  String? pageHtml,
}) => saveDesktopWebSession(
  client: client,
  identity: identity,
  cookies: cookies,
  sessionCookieNames: redditSessionCookieNames,
  userAgent: userAgent,
  webStorage: webStorage,
);

/// Saves a Custom Host website session captured from a
/// desktop browser window. Cookie names are not known in
/// advance, so the whole own-host jar merges in.
Future<bool> saveCustomHostDesktopWebSession({
  required IdentityClient client,
  required Identity identity,
  required Map<String, String> cookies,
  String? userAgent,
  Map<String, String> webStorage = const {},
  String? pageHtml,
}) => saveDesktopWebSession(
  client: client,
  identity: identity,
  cookies: cookies,
  sessionCookieNames: const {},
  userAgent: userAgent,
  webStorage: webStorage,
);

/// Saves Rule34 from the desktop capture (§686/§687):
/// only the API pair shown on Kurosearch Account saves.
Future<bool> saveRule34DesktopWebSession({
  required IdentityClient client,
  required Identity identity,
  required Map<String, String> cookies,
  String? userAgent,
  Map<String, String> webStorage = const {},
  String? pageHtml,
}) async {
  final ({String userId, String apiKey})? credentials =
      parseRule34CredentialsFromPage(pageHtml);
  if (credentials == null) return false;
  return saveRule34CredentialsToIdentity(
    client: client,
    target: identity,
    credentials: credentials,
    userAgent: userAgent,
  );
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
  // The host itself, a parent domain cookie, or a subdomain of
  // the host (old.reddit.com cookies for a reddit.com identity:
  // the session is minted on www but read on old).
  return name == host || host.endsWith('.$name') || name.endsWith('.$host');
}

bool _mapsEqual(Map<String, String> a, Map<String, String> b) {
  if (a.length != b.length) return false;
  for (final MapEntry<String, String> entry in a.entries) {
    if (b[entry.key] != entry.value) return false;
  }
  return true;
}
