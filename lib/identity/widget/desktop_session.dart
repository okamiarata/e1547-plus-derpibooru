import 'dart:async';
import 'dart:io' show HttpHeaders;
import 'package:desktop_webview_window/desktop_webview_window.dart'
    show WebviewCookie;
import 'package:e1547/account/account.dart';
import 'package:e1547/account/widget/cookie.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// §1200: the embedded Linux plugin reports EVERY frame's
/// navigation (§1109), so the controller's reported URL can
/// be a subframe's — Kurosearch Account loads a Firebase
/// auth iframe, whose `*.firebaseapp.com` URL overwrote the
/// reported URL, the poll judged the capture as sitting on
/// an external auth page and returned before probing, and
/// Confirm stayed opaque with the complete pair visible on
/// screen (Okami PC 2026-12-30, build §1162–§1189; §1178's
/// innerText probe never even ran). The page's own
/// `location.href` is the main frame and wins whenever it
/// reads as a web URL; the reported URL is only the
/// fallback when the bridge cannot read it yet.
String? desktopCapturePageUrl({
  required String? reportedUrl,
  required String? locationHref,
}) {
  final String? href = locationHref?.trim();
  if (href != null && href.isNotEmpty) {
    final Uri? uri = Uri.tryParse(href);
    if (uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty) {
      return href;
    }
  }
  return reportedUrl;
}

/// Saves cookies captured from a desktop sign-in page into an
/// identity's headers.
typedef DesktopSessionSaver =
    Future<bool> Function({
      required IdentityClient client,
      required Identity identity,
      required Map<String, String> cookies,
      String? userAgent,
      Map<String, String> webStorage,
      String? pageHtml,
      // §1330: family service being captured
      // ('pixiv'/'fanbox'/'booth'), which may differ
      // from the identity host.
      String? pixivFamilyService,
    });

/// The desktop page that captures a website session — the desktop
/// twin of the mobile `CookieCapturePage` flows (see
/// `philomenaWebSessionCapturePage` / `furAffinityWebSessionCapturePage`).
///
/// §1074: the sign-in form is an inline WebView in this page
/// (WebView2 on Windows, bundled WPE WebKit on Linux), never a
/// separate native window. The user signs in there for real and
/// the app reads its cookies exactly like mobile capture.
///
/// Saving is always manual, exactly like mobile: the Confirm button
/// stays disabled until the capture is complete (session values,
/// clearance where the site issues one, and a page proving the
/// login), and only tapping it saves, after re-verifying. The
/// page never saves or closes itself; leaving without Confirm
/// saves nothing.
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

  /// Instructions shown while the sign-in page is open.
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
            'sign-in page below (solve the bot '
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
  FurAffinityDesktopSessionCapturePage({super.key, required super.identity})
    : super(
        // §1167: seeded home when a session is stored, so
        // Reconnect shows the signed page, not a Login form
        // under a signed-in nav with Confirm opaque.
        signInPath: furAffinityCaptureInitialPath(
          hasStoredSession: hasStoredWebsiteSession(identity),
        ),
        sessionCookieNames: furAffinitySessionCookieNames,
        instructions:
            'Sign in with your username and password in the '
            'sign-in page below (solve the bot '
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
             'Sign in on FANBOX itself in the sign-in page '
                 'that just opened, with your Pixiv account '
                 '(same account, distinct session — signing '
                 'in on Pixiv alone does not sign you in on '
                 'FANBOX). When the Confirm button lights up, '
                 'tap it to save the FANBOX session.',
           'booth' =>
             'Sign in on BOOTH itself in the sign-in page '
                 'that just opened, with your Pixiv account '
                 '(same account, distinct session — signing '
                 'in on Pixiv alone does not sign you in on '
                 'BOOTH). When the Confirm button lights up, '
                 'tap it to save the BOOTH session.',
           _ =>
             'Sign in with your Pixiv account in the sign-in '
                 'page below (solve the bot check '
                 'if it appears). FANBOX and BOOTH have their '
                 'own options below, like on Android — same '
                 'account, distinct session each. When the '
                 'Confirm button lights up, '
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
            'sign-in page below and sign in there. '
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
        signInUrl: isEhentaiFamilyHost(identity.host)
            // §1186: forum login like mobile, never the
            // gallery index (generic '/' branch).
            ? ehentaiCaptureInitialUrl()
            : isInkbunnyHost(identity.host)
            // §1160/§1166: login page with no stored
            // session; seeded home when one is stored, so
            // Reconnect shows the signed page, not Login.
            ? inkbunnyCaptureInitialUrl(
                hasStoredSession: hasStoredWebsiteSession(identity),
              )
            : isItchHost(identity.host)
            // §1136: same login page mobile capture opens.
            ? itchLoginUrl
            : (JsonGallerySpecs.instance.forHost(identity.host)?.loginUrl ?? '')
                  .isNotEmpty
            ? JsonGallerySpecs.instance.forHost(identity.host)!.loginUrl
            : null,
        signInPath:
            !isEhentaiFamilyHost(identity.host) &&
                !isInkbunnyHost(identity.host) &&
                !isItchHost(identity.host) &&
                (JsonGallerySpecs.instance.forHost(identity.host)?.loginUrl ??
                        '')
                    .isEmpty
            ? '/'
            : null,
        sessionCookieNames: const {},
        instructions: isEhentaiFamilyHost(identity.host)
            ? 'Sign in on the E-Hentai forum itself in the '
                  'sign-in page that just opened (no password '
                  'is entered in the app). ExHentai also needs '
                  'an account approved for ExHentai access. '
                  'When the Confirm button lights up, tap it '
                  'to save the session. Nothing is saved '
                  'automatically.'
            : isFurTrackHost(identity.host)
            ? 'Tap the profile icon at the top right of '
                  'FurTrack and choose Log In. When the Confirm '
                  'button lights up, tap it to save the session. '
                  'Nothing is saved automatically.'
            : 'Sign in on the website in the sign-in page '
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

/// §1135 desktop SoFurry website-session complement:
/// embedded capture like mobile, Confirm opaque until the
/// signed-in page proves the expected account, manual save.
class SoFurryDesktopSessionCapturePage extends DesktopSessionCapturePage {
  SoFurryDesktopSessionCapturePage({super.key, required super.identity})
    : super(
        signInUrl: 'https://sofurry.com/',
        sessionCookieNames: const {},
        instructions:
            'Optional complement to PAT/OAuth for Adult '
            'content and likes. Sign in on SoFurry itself '
            'in the sign-in page below. When the Confirm '
            'button lights up, tap it to save. Nothing is '
            'saved automatically.',
        notSignedInMessage:
            'No SoFurry website session found yet — sign '
            'in on SoFurry first, then tap Confirm.',
        saveSession: saveCustomHostDesktopWebSession,
        expectedUsername:
            soFurrySessionFromHeaders(identity.headers)?.username ??
            identity.username,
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
            'Sign in on Tailspace itself in the sign-in page '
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
/// opens below; never rule34.xxx or the demo.
/// Confirm lights on the complete API pair.
class Rule34DesktopSessionCapturePage extends DesktopSessionCapturePage {
  const Rule34DesktopSessionCapturePage({super.key, required super.identity})
    : super(
        signInUrl: rule34LoginUrl,
        sessionCookieNames: const {},
        instructions:
            'Open Kurosearch Account in the sign-in page '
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

/// §969/§1074: login and confirmador both live in the app.
/// Readiness, the opaque check and the manual save tap are
/// this in-app bar: opaque until a session is detected, and
/// nothing saves until Okami taps Confirm here.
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
                child: Text(context.tr('Reload sign-in page')),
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
  final InlineDesktopWebViewController _webview =
      InlineDesktopWebViewController();
  Timer? _poll;
  bool _saving = false;
  bool _done = false;
  final int _webViewGeneration = 0;

  // §845: the capture left for an external identity
  // provider (Google/Apple/…) at least once; landing
  // back on the source with its session cookie is the
  // return proof (see customHostCaptureSessionReady).
  bool _sawExternalAuth = false;

  // §1097: Hanimu's proof is async (/api/me naming
  // user.username); the poll refreshes it and
  // _signedIn reads it. Guest answers null and
  // Confirm stays opaque; saving is manual only.
  bool _hanimuSignedIn = false;
  // §1449: MangaDex /user/me proof (mobile twin).
  bool _mangaDexSignedIn = false;

  // §1138: Pixiv-family service currently being signed
  // in on desktop. Android capture shows Pixiv/FANBOX/
  // BOOTH shortcut options inside the page; PC showed
  // none, only text pointing at Edit account. The
  // options switch service + own sign-in page here,
  // each with its own readiness proof, never mixing
  // sessions.
  late String _pixivService = widget.pixivFamilyService;

  // §845: one refresh at a time, like mobile
  // (_refreshingReadiness) and Streaming desktop
  // (_checking) — overlapping polls could overwrite a
  // fresh signed-in snapshot with a stale auth-page one.
  bool _refreshing = false;

  // §681: manual Rule34 pair typed in the app when
  // Kurosearch Account does not show it below.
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

  // §1166 amendment: one fresh-login reload after
  // Inkbunny's Invalid request token rejection; a second
  // one surfaces the honest banner instead of looping.
  bool _inkbunnyInvalidReloaded = false;

  String get _host => linkToDisplay(widget.identity.host);

  String get _signInUrl =>
      widget.signInUrl ??
      '${normalizeHostUrl(widget.identity.host)}${widget.signInPath}';

  /// §1158: stored session cookies seeded into the embedded
  /// jar on open/Reconnect, scoped to the capture hosts.
  List<WebviewCookie> get _seedCookies {
    // §1451: nhentai reconnect is a fresh login —
    // expire the token pair in the persistent jar
    // instead of seeding the dead stored pair (mobile
    // twin in cookie.dart). Stored app session
    // untouched until Confirm on the fresh login.
    if (!captureSeedsStoredSession(widget.identity.host)) {
      return [
        for (final String name in nhentaiCaptureClearCookieNames)
          WebviewCookie(
            name: name,
            value: '',
            domain: '.nhentai.net',
            path: '/',
            expires: DateTime.fromMillisecondsSinceEpoch(0),
            secure: true,
            httpOnly: false,
            sessionOnly: false,
          ),
      ];
    }
    final Map<String, String> stored = storedWebsiteSessionCookies(
      widget.identity,
    );
    if (stored.isEmpty) return const [];
    // §1166 amendment: seed only the sign-in twin, never
    // www+apex duplicates of the same session cookie —
    // duplicate `sess` values make Inkbunny judge the
    // login token against the other cookie (Invalid
    // request). Distinct family hosts keep their seed.
    final List<String> domains = captureSeedDomains(
      signInUrl: _signInUrl,
      captureUrls: captureUrlsForHost(widget.identity.host),
    );
    // §1303: family seed per-domain own-service only;
    // planting every cookie on every family domain made
    // foreign duplicates compete in the jar.
    // §1314: own-service per domain still planted the
    // plaza cookie on booth.pm AND accounts.booth.pm
    // beside the persistent jar's guest parent-domain
    // mint — three same-name cookies, BOOTH judged the
    // guest. Family seeds once per cookie, parent
    // domain (pixivFamilySeedCookies).
    final bool family =
        isPixivHost(widget.identity.host) ||
        isBoothHost(widget.identity.host) ||
        isFanboxHost(widget.identity.host);
    if (family) {
      return [
        for (final seed in pixivFamilySeedCookies(stored))
          WebviewCookie(
            name: seed.name,
            value: seed.value,
            domain: seed.domain,
            path: '/',
            expires: null,
            secure: true,
            httpOnly: false,
            sessionOnly: false,
          ),
      ];
    }
    return [
      for (final String domain in domains)
        for (final MapEntry<String, String> e in stored.entries)
          if (!isCloudflareCookie(e.key))
            WebviewCookie(
              name: e.key,
              value: e.value,
              // §1394: nhentai tokens on the parent
              // domain (apex + www), never host-only.
              domain: captureSeedDomainForHost(widget.identity.host, domain),
              path: '/',
              expires: null,
              secure: true,
              httpOnly: false,
              sessionOnly: false,
            ),
    ];
  }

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
        isBoothHost(widget.identity.host) ||
        isFanboxHost(widget.identity.host)) {
      return pixivFamilyServiceCaptureReady(
        service: _pixivService,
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
    if (isInkbunnyHost(widget.identity.host)) {
      // §1160: desktop used generic Custom Host proof, so
      // Inkbunny signed page never lit Confirm on PC.
      return inkbunnyCaptureSessionReady(
        cookies: _cookies,
        pageHtml: html,
        expectedUsername: widget.expectedUsername,
      );
    }
    if (isWeasylHost(widget.identity.host)) {
      // §1172: desktop used generic Custom Host proof, whose
      // candidate-cookie gate Weasyl's session cookie name
      // falls outside, so a signed-in page (Welcome/settings/
      // log out) never lit Confirm on PC. Mobile twin proof.
      return weasylCaptureSessionReady(
        cookies: _cookies,
        pageHtml: html,
        expectedUsername: widget.expectedUsername,
      );
    }
    if (isItchHost(widget.identity.host)) {
      // §1172 audit: same twin — itch.io has its own mobile
      // proof but desktop judged it by the generic gate.
      return itchCaptureSessionReady(
        cookies: _cookies,
        pageHtml: html,
        pageUrl: _pageUrl,
        expectedUsername: widget.expectedUsername,
      );
    }
    if (isHanimuHost(widget.identity.host)) {
      return _hanimuSignedIn;
    }
    if (isMangaDexHost(widget.identity.host)) {
      // §1449: marker proof OR /user/me proof.
      return _mangaDexSignedIn ||
          customHostCaptureSessionReady(
            cookies: _cookies,
            pageHtml: html,
            pageUrl: _pageUrl,
            expectedUsername: widget.expectedUsername,
            webStorage: _webStorage,
            host: widget.identity.host,
            returnedFromExternalAuth: _sawExternalAuth,
          );
    }
    if (isCustomHostWebsiteSessionHost(widget.identity.host) ||
        isFListHost(widget.identity.host) ||
        isTailspaceHost(widget.identity.host) ||
        isSoFurryHost(widget.identity.host) ||
        // §1135: sisters routed to desktop capture;
        // same manual proof, never mobile WebView.
        isInkbunnyHost(widget.identity.host) ||
        isWeasylHost(widget.identity.host) ||
        isItchHost(widget.identity.host) ||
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
    _poll = Timer.periodic(const Duration(seconds: 2), (_) {
      unawaited(_refreshCookies());
    });
  }

  void _onWebViewCreated() => unawaited(_refreshCookies());

  bool _allowNavigation(Uri uri) {
    if (captureExternalAuthHost(widget.identity.host, uri)) {
      _sawExternalAuth = true;
    }
    return captureHostNavigationAllowed(widget.identity.host, uri);
  }

  /// §1138: switch Pixiv-family service inside the
  /// desktop capture, like Android's shortcuts. Own
  /// page per service; Confirm proof follows it.
  Future<void> _switchPixivService(String service) async {
    if (_saving || _done || service == _pixivService) return;
    setState(() {
      _pixivService = service;
      _error = null;
      _pageHtml = null;
      _pageUrl = null;
    });
    await _webview.launch(switch (service) {
      'fanbox' => fanboxHomeUrl,
      'booth' => boothHomeUrl,
      _ => pixivLoginUrl,
    });
    unawaited(_refreshCookies());
  }

  Future<void> _reloadSignIn() async {
    setState(() => _error = null);
    await _webview.launch(_signInUrl);
    unawaited(_refreshCookies());
  }

  /// Reads the sign-in page's cookies (and the user agent, once)
  /// into the latest snapshot. Confirm saves those values into
  /// the identity headers; nothing is saved before that tap.
  Future<void> _refreshCookies() async {
    final InlineDesktopWebViewController webview = _webview;
    if (!webview.isReady || _done || _refreshing) return;
    _refreshing = true;
    try {
      // §1200: judge the main frame's real URL, never a
      // subframe report (see desktopCapturePageUrl).
      String? pageUrl = desktopCapturePageUrl(
        reportedUrl: webview.url ?? _pageUrl,
        locationHref: await _readLocationHref(webview),
      );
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
        // opaque below bar too.
        return;
      }
      // §1137: adblock in-page popunders (Pawchive
      // AliExpress) on every poll; login/captcha hosts
      // stay allowed in the script itself. §1184: same
      // poll unlocks fixed-height login pages clipped
      // by the embedded viewport (commissions.gg «Or»).
      try {
        await webview.evaluateJavaScript(
          captureAdblockScript(widget.identity.host),
        );
        await webview.evaluateJavaScript(captureScrollUnlockScript);
      } on Object {
        // A failed injection proves nothing extra.
      }
      final List<WebviewCookie> all = await webview.cookiesFor([
        _signInUrl,
        normalizeHostUrl(widget.identity.host),
        // §1303: family harvest every service origin
        // (accounts.booth.pm included), like mobile.
        if (isPixivHost(widget.identity.host) ||
            isBoothHost(widget.identity.host) ||
            isFanboxHost(widget.identity.host))
          ...pixivFamilyCaptureUrls,
        if (pageUrl != null) pageUrl,
      ]);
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
      pageHtml ??= await _readPageHtml(webview, pageUrl: pageUrl) ?? _pageHtml;
      if (!mounted) return;
      // §1166 amendment: Inkbunny Invalid request means the
      // login form token and the jar's session cookie no
      // longer match; that page can never succeed. Reload
      // a fresh login.php once (matching token+cookie
      // pair), then banner honestly instead of looping.
      if (isInkbunnyHost(widget.identity.host) &&
          inkbunnyCaptureInvalidRequest(pageHtml: pageHtml, pageUrl: pageUrl)) {
        Logger('SessionDetect').info(
          'SessionDetect leg host=${widget.identity.host} '
          'outcome=invalid-request '
          'reloaded=$_inkbunnyInvalidReloaded '
          'cookies=${(cookies.keys.toList()..sort()).join(',')} '
          'stored=${hasStoredWebsiteSession(widget.identity) ? 'present' : 'absent'} '
          'seeded=${_seedCookies.isNotEmpty}',
        );
        if (!_inkbunnyInvalidReloaded) {
          _inkbunnyInvalidReloaded = true;
          _pageHtml = null;
          _pageUrl = inkbunnyLoginUrl;
          await webview.launch(inkbunnyLoginUrl);
          return;
        }
        if (_error == null && mounted) {
          setState(
            () => _error =
                'Inkbunny rejected the login token again. '
                'Tap Reload sign-in page and sign in on the '
                'fresh page; nothing was saved.',
          );
        }
      }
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
          agent != _userAgent ||
          !_mapsEqual(cookies, _cookies) ||
          // §1148: a page that gains the Kurosearch pair
          // (or the fallback banner) without cookie/agent
          // change still repaints and logs detection.
          pageHtml != _pageHtml;
      _pageHtml = pageHtml;
      _pageUrl = pageUrl;
      // §1132: judge the fresh snapshot, not the stale
      // cookie map — _signedIn read _cookies before the
      // assignment below, so a poll whose cookies had
      // just landed could miss lighting Confirm.
      _cookies = cookies;
      _userAgent = agent;
      if (isHanimuHost(widget.identity.host)) {
        // §1097: ask /api/me with the captured
        // cookies; only a named username lights
        // Confirm, guest cookies never do.
        final bool signed =
            cookies.isNotEmpty && await hanimuSessionAuthenticated(cookies);
        if (!mounted) return;
        if (signed != _hanimuSignedIn) {
          setState(() => _hanimuSignedIn = signed);
        }
      }
      if (isMangaDexHost(widget.identity.host)) {
        final bool signed = await mangaDexSessionAuthenticated(_webStorage);
        if (!mounted) return;
        if (signed != _mangaDexSignedIn) {
          setState(() => _mangaDexSignedIn = signed);
        }
      }
      if (changed || _signedIn != wasSignedIn) {
        // §1132: named detection leg, no values, so a
        // Confirm that stays opaque says which leg is
        // missing in the exported log.
        Logger('SessionDetect').info(
          'SessionDetect leg host=${widget.identity.host} '
          'outcome=${_signedIn ? 'ready' : 'waiting'} '
          'cookies=${(cookies.keys.toList()..sort()).join(',')} '
          'pageProof=${pageHtml != null && isFurAffinityHost(widget.identity.host)
              ? furAffinityCapturePageProvesLogin(pageHtml)
              : pageHtml != null && isInkbunnyHost(widget.identity.host)
              ? inkbunnyCaptureSessionReady(cookies: cookies, pageHtml: pageHtml, expectedUsername: widget.expectedUsername)
              : pageHtml != null && isWeasylHost(widget.identity.host)
              ? weasylCaptureSessionReady(cookies: cookies, pageHtml: pageHtml, expectedUsername: widget.expectedUsername)
              : pageHtml != null && isItchHost(widget.identity.host)
              ? itchCaptureSessionReady(cookies: cookies, pageHtml: pageHtml, pageUrl: pageUrl, expectedUsername: widget.expectedUsername)
              : pageHtml != null && (widget.identity.host.toLowerCase().contains('artistalley.org') || isPawchiveHost(widget.identity.host) || widget.identity.host.toLowerCase().contains('vgen.co') || isNhentaiHost(widget.identity.host))
              // §1174/§1180/§1220: name the Artist Alley / Pawchive / VGen proof leg.
              // §1394: nhentai too — pageProof names the token proof.
              ? customHostCaptureSessionReady(cookies: cookies, pageHtml: pageHtml, pageUrl: pageUrl, expectedUsername: widget.expectedUsername, webStorage: _webStorage, host: widget.identity.host)
              : '-'} '
          'pair=${isRule34Host(widget.identity.host) ? (rule34CaptureSessionReady(pageHtml: pageHtml, pageUrl: pageUrl) ? 'found' : 'missing') : '-'} '
          'stored=${hasStoredWebsiteSession(widget.identity) ? 'present' : 'absent'} '
          'seeded=${_seedCookies.isNotEmpty}',
        );
        setState(() {});
      }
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
      // §1166: Inkbunny out — its proof needs the hidden
      // general-global_token input, which the visible-text
      // probe never carries, so Confirm stayed opaque on a
      // signed-in page (Okami 2026-12-29 22:57 CST). Mobile
      // reads outerHTML for Inkbunny; desktop twin does too.
      isWeasylHost(widget.identity.host) ||
      isItchHost(widget.identity.host) ||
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
      isBatCaveHost(widget.identity.host) ||
      // §1097: Hanimu SPA capture probe (mobile twin).
      isHanimuHost(widget.identity.host);

  Future<({String pageHtml, Map<String, String> webStorage})?>
  _readCaptureProbe(InlineDesktopWebViewController webview) async {
    try {
      final Object? result = await webview.evaluateJavaScript(
        // §1449: small MangaDex header probe (mobile twin).
        isMangaDexHost(widget.identity.host)
            ? mangaDexCaptureProbeScript
            : customHostCaptureProbeScript,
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

  Future<String?> _readUserAgent(InlineDesktopWebViewController webview) async {
    try {
      final Object? result = await webview.evaluateJavaScript(
        'navigator.userAgent',
      );
      // §1155: the embedded Linux bridge JSON-encodes
      // string results; storing the quoted agent would
      // present a different agent than the login used.
      final String? agent = decodeJavaScriptString(result)?.trim();
      return agent == null || agent.isEmpty ? null : agent;
    } on Object catch (_) {
      return null;
    }
  }

  /// §1200: the main frame's own URL (see
  /// desktopCapturePageUrl); null when the bridge cannot
  /// read it yet, so the reported URL stays the fallback.
  Future<String?> _readLocationHref(
    InlineDesktopWebViewController webview,
  ) async {
    try {
      final Object? result = await webview.evaluateJavaScript('location.href');
      final String? href = decodeJavaScriptString(result)?.trim();
      return href == null || href.isEmpty ? null : href;
    } on Object catch (_) {
      return null;
    }
  }

  Future<String?> _readPageHtml(
    InlineDesktopWebViewController webview, {
    String? pageUrl,
  }) async {
    try {
      // Pixiv family: same small marker probe as mobile —
      // outerHTML serializes the FANBOX isLoggedIn meta
      // marker with &quot; quotes.
      if (isRule34Host(widget.identity.host)) {
        // §686/§687: probe only Kurosearch pages.
        // §1200: judge this poll's real main-frame URL,
        // not the previous poll's snapshot.
        final Uri? uri = Uri.tryParse(pageUrl ?? _pageUrl ?? '');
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
      // §1155: same JSON-encoded bridge result as the
      // probes above — undecoded outerHTML is an escaped
      // quoted string no selector matches, so a signed-in
      // FurAffinity profile never proved the login and
      // Confirm never lit on PC.
      final String? html = decodeJavaScriptString(result)?.trim();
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
      final bool saved = await widget.saveSession(
        client: client,
        identity: widget.identity,
        cookies: _cookies,
        userAgent: _userAgent,
        webStorage: _usesWebStorageProof ? _webStorage : const {},
        pageHtml: _pageHtml,
        pixivFamilyService: _pixivService,
      );
      // §1314 amendment (Okami 2026-12-31 15:21 CST, PC
      // log): BOOTH page signed in with plaza cookie,
      // SessionDetect stored=absent seeded=false, and
      // Favorites right after still hidden seeded=0 401.
      // _save ignored the saver's verdict and closed as
      // success even when nothing persisted (mobile twin
      // already checks). Name the leg, keep the page
      // open on a failed save, never claim saved.
      Logger('SessionSave').info(
        'SessionSave leg host=${widget.identity.host} '
        'outcome=${saved ? 'saved' : 'not-saved'} '
        'cookies=${(_cookies.keys.toList()..sort()).join(',')}',
      );
      if (!saved) {
        if (!mounted) return;
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr(
                'Nothing was saved — the session is '
                'incomplete. Finish signing in, then tap '
                'Confirm again.',
              ),
            ),
          ),
        );
        return;
      }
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

  Future<void> _closeBrowser() async {
    _poll?.cancel();
    _poll = null;
    _webview.dispose();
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null) ...[
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                const SizedBox(height: 8),
              ],
              Text(
                widget.instructions,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              // §1155: the embedded page's jar is per
              // attempt, so reopening capture can show the
              // login form again even though the session
              // Confirm saved persists in the app. Say so
              // instead of looking unsaved.
              // §1156: every source, like Picarto already
              // did — not FurAffinity alone (§1155).
              if (hasStoredWebsiteSession(widget.identity)) ...[
                const SizedBox(height: 8),
                Text(
                  context.tr(
                    'A session for $_host is already saved in FluffyHoofs. This page may ask you to sign in again to reconnect it; leaving without Confirm keeps the saved session.',
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              // §1138: same Pixiv/FANBOX/BOOTH options
              // Android capture shows, on PC too.
              if (isPixivHost(widget.identity.host) ||
                  isBoothHost(widget.identity.host) ||
                  isFanboxHost(widget.identity.host)) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (service, label) in [
                      ('pixiv', 'Pixiv'),
                      ('fanbox', 'FANBOX'),
                      ('booth', 'BOOTH'),
                    ])
                      OutlinedButton(
                        onPressed: _saving
                            ? null
                            : () => unawaited(_switchPixivService(service)),
                        style: _pixivService == service
                            ? OutlinedButton.styleFrom(
                                backgroundColor: Theme.of(
                                  context,
                                ).colorScheme.primaryContainer,
                                // §1205: never the default
                                // primary foreground on the
                                // primary fill — gold on gold
                                // hid the selected label.
                                foregroundColor: onAccentColor(
                                  Theme.of(
                                    context,
                                  ).colorScheme.primaryContainer,
                                ),
                              )
                            : null,
                        child: Text(label),
                      ),
                  ],
                ),
              ],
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
                                'sign-in page, or enter '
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
              const SizedBox(height: 12),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: InlineDesktopWebView(
                    key: ValueKey(_webViewGeneration),
                    initialUrl: _signInUrl,
                    initialCookies: _seedCookies,
                    controller: _webview,
                    shouldAllowNavigation: _allowNavigation,
                    onCreated: _onWebViewCreated,
                    onLoadError: (url, message) {
                      if (!mounted || _done) return;
                      setState(
                        () => _error =
                            'The sign-in page could not load '
                            '($message). Reload it below; '
                            'nothing was saved.',
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 12),
              // §969: confirmador inside the app, opaque
              // until detected, save only on the tap.
              DesktopSessionConfirmBar(
                ready: _confirmReady,
                saving: _saving,
                onConfirm: _save,
                onCancel: _saving ? null : _cancel,
                onShowSignIn: _saving ? null : () => unawaited(_reloadSignIn()),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Picks one value per cookie name from a inline desktop WebView's whole jar for [identityHost].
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
  // §1253 amendment (Okami 2026-12-30 19:17 CST: «la cuenta si
  // esta guardada cuando se abre la ventana»): FurAffinity reads
  // canonical www (§1223), but the identity host is the apex, so
  // exact-host scoring preferred stale apex a/b and dropped the
  // www cf_clearance the live window had just earned. The saved
  // session then challenged on Dio and sign-in was re-offered
  // over the signed-in window. Canonical www is exact here.
  final String exactHost = isFurAffinityHost(identityHost)
      ? 'www.furaffinity.net'
      : _exactHostName(identityHost);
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
          !isPixivFamilySessionCookieNameForHost(domain, cookie.name)) {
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

/// Saves cookies captured from a desktop sign-in page into the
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
  String? pixivFamilyService,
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
  // §1303 (Okami 2026-12-31 13:11 CST, PC + log): the
  // Pixiv-family saver passes every family session name,
  // and removing them all before adding the capture
  // wiped a sibling's saved session whenever that
  // capture's jar did not carry it — reconnecting Pixiv
  // deleted BOOTH's plaza session (hidden seeded=0,
  // Favorites/like 401, sign-in page guest under a
  // "session already saved" banner). Replace only the
  // session cookies this capture actually carries
  // (§137 own-service rule); siblings stay saved.
  // §1329 log amendment (19:14 CST log): stored jar may
  // sit under `Cookie` (family sync) while this saver
  // writes `cookie`; reading only lowercase left BOTH
  // keys and first-match readers kept the stale jar
  // (plaza saved yet seeded=0/stored=absent). Merge
  // every cookie-cased entry; canonicalize below.
  final Map<String, String> jar =
      parseCookieHeader(pixivFamilyStoredCookieHeader(headers))..removeWhere(
        (name, value) =>
            isCloudflareCookie(name) ||
            (sessionCookieNames.contains(name) &&
                (cookies[name] ?? '').isNotEmpty) ||
            // §1329: same-service replace by predicate —
            // a signed plaza variant must evict the old
            // guest suffix, not sit beside it.
            pixivFamilyCaptureReplacesStoredCookie(name, [
              for (final MapEntry<String, String> e in cookies.entries)
                if (e.value.isNotEmpty) e.key,
            ]),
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
    // §1329 log amendment: exactly one canonical cookie
    // key survives the save.
    headers.removeWhere((key, value) => key.toLowerCase() == 'cookie');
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
  // §1303: each family service reports its OWN session
  // saved; a signed PHPSESSID never proves BOOTH/FANBOX.
  // §1330: judge the service being captured, not the
  // identity host — a FANBOX capture on the Pixiv
  // identity proved FANBOX at readiness, then this
  // verdict demanded Pixiv's PHPSESSID and answered
  // "session is incomplete" over a written jar.
  if (isBoothHost(identity.host) ||
      isFanboxHost(identity.host) ||
      isPixivHost(identity.host)) {
    return pixivFamilySaveVerdict(
      service:
          pixivFamilyService ??
          (isBoothHost(identity.host)
              ? 'booth'
              : isFanboxHost(identity.host)
              ? 'fanbox'
              : 'pixiv'),
      cookies: cookies,
    );
  }
  if (isRedditHost(identity.host)) {
    return redditCaptureHasSession(cookies.keys);
  }
  // §1325 (Okami 2026-12-31 18:58 CST, PC build
  // §1310–§1321): PawPalz signed in, Confirm lit, tap
  // answered "session is incomplete" — the jar above
  // WAS written, but PawPalz was missing from the
  // hand-kept host list here (§1166 class again), so
  // the verdict fell through to the empty
  // sessionCookieNames check and reported unsaved.
  // Every custom-saver host passes NO session cookie
  // names (PawPalz, Sheezy, Tumblr, Picarto, Itaku,
  // MyGallery, nhentai, TMOHentai, Comix, BatCave,
  // Hanimu, MangaDex, ToonKotsu, Newgrounds, Hanime,
  // Pawchive, Artist Alley, VGen…): for them a
  // written jar/storage IS the save, like mobile
  // saveCapturedCookiesToIdentity. Named-cookie
  // savers (Philomena) keep their name check; the
  // own-session proofs above stay untouched.
  // §1327 (Okami 2026-12-31 19:03 CST, PC build
  // §1310–§1321): Tumblr Confirm answered the same
  // "session is incomplete" — the sister §1325 named,
  // confirmed on device; this verdict is its fix too.
  // §1334 (Okami 2026-12-31 19:29 CST, PC build
  // §1310–§1321): nhentai Confirm answered it too —
  // another sister §1325 named (custom saver, no
  // cookie names), confirmed on device; jar/storage
  // written is its save, access_token included.
  if (sessionCookieNames.isEmpty) {
    return cookies.values.any((value) => value.isNotEmpty) ||
        encodedStorage != null;
  }
  return sessionCookieNames.any((name) => (cookies[name] ?? '').isNotEmpty);
}

/// Saves a Philomena website session captured from a desktop
/// sign-in page (see [saveDesktopWebSession]).
Future<bool> savePhilomenaDesktopWebSession({
  required IdentityClient client,
  required Identity identity,
  required Map<String, String> cookies,
  String? userAgent,
  Map<String, String> webStorage = const {},
  String? pageHtml,
  String? pixivFamilyService,
}) => saveDesktopWebSession(
  client: client,
  identity: identity,
  cookies: cookies,
  sessionCookieNames: philomenaSessionCookieNames,
  userAgent: userAgent,
  webStorage: webStorage,
);

/// Saves a FurAffinity website session captured from a desktop
/// sign-in page (see [saveDesktopWebSession]): the `a` + `b`
/// cookies are the whole login.
Future<bool> saveFurAffinityDesktopWebSession({
  required IdentityClient client,
  required Identity identity,
  required Map<String, String> cookies,
  String? userAgent,
  Map<String, String> webStorage = const {},
  String? pageHtml,
  String? pixivFamilyService,
}) => saveDesktopWebSession(
  client: client,
  identity: identity,
  cookies: cookies,
  sessionCookieNames: furAffinitySessionCookieNames,
  userAgent: userAgent,
  webStorage: webStorage,
);

/// Saves a Pixiv website session captured from a desktop
/// sign-in page (see [saveDesktopWebSession]).
Future<bool> savePixivDesktopWebSession({
  required IdentityClient client,
  required Identity identity,
  required Map<String, String> cookies,
  String? userAgent,
  Map<String, String> webStorage = const {},
  String? pageHtml,
  String? pixivFamilyService,
}) => saveDesktopWebSession(
  client: client,
  identity: identity,
  cookies: cookies,
  sessionCookieNames: pixivFamilySessionCookieNames,
  userAgent: userAgent,
  webStorage: webStorage,
  pixivFamilyService: pixivFamilyService,
);

/// Saves a Reddit website session captured from a desktop
/// sign-in page (see [saveDesktopWebSession]).
Future<bool> saveRedditDesktopWebSession({
  required IdentityClient client,
  required Identity identity,
  required Map<String, String> cookies,
  String? userAgent,
  Map<String, String> webStorage = const {},
  String? pageHtml,
  String? pixivFamilyService,
}) => saveDesktopWebSession(
  client: client,
  identity: identity,
  cookies: cookies,
  sessionCookieNames: redditSessionCookieNames,
  userAgent: userAgent,
  webStorage: webStorage,
);

/// Saves a Custom Host website session captured from a
/// desktop sign-in page. Cookie names are not known in
/// advance, so the whole own-host jar merges in.
Future<bool> saveCustomHostDesktopWebSession({
  required IdentityClient client,
  required Identity identity,
  required Map<String, String> cookies,
  String? userAgent,
  Map<String, String> webStorage = const {},
  String? pageHtml,
  String? pixivFamilyService,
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
  String? pixivFamilyService,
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
