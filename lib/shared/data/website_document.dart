import 'dart:async';
import 'dart:convert';

/// Registry for reading a page through the app's hidden WebView
/// (a real browser) when plain HTTP is walled off (403/bot
/// check) — the FurAffinity fallback pattern, shared with
/// db.fursuit.me and Reddit as their last-try transport.
///
/// The data layer cannot import the WebView executor (it lives
/// with the post layer / widget tree), so the host widget
/// registers the reader here.
typedef WebsiteDocumentReader =
    Future<String> Function({
      required String host,
      required String url,
      Map<String, String> seedCookies,
      // §1181 log amendment: some sessions live in Web
      // Storage, not cookies (Sheezy: capture ready with
      // only cf_clearance in the jar), so a cookie-seeded
      // hidden leg still ran guest. Seed storage too.
      Map<String, String> seedWebStorage,
    });

WebsiteDocumentReader? websiteDocumentReader;

/// §1181: document-created script seeding saved Web
/// Storage entries before page scripts read them.
/// Values never log; callers log the count only.
String hiddenSeedWebStorageJs(Map<String, String> entries) {
  if (entries.isEmpty) return '';
  final String encoded = jsonEncode(entries);
  return 'try{var e=$encoded;'
      'for(var k in e){try{localStorage.setItem(k,e[k]);}catch(_){}'
      'try{sessionStorage.setItem(k,e[k]);}catch(_){}}}catch(_){}';
}

/// Fetches [url] as JSON from inside the hidden WebView,
/// standing on [pageUrl] first (§304 FANBOX): some signed
/// APIs only answer the site's own XHR shape — Origin/
/// Referer of the www page, `sec-fetch-mode: cors`,
/// credentials included (HAR 2026-12-13:
/// `creator.listFollowing` / `creator.listRecommended`
/// from www.fanbox.cc). A top-level navigation straight
/// to the API document is a different request shape
/// (no Origin, navigate mode) and the signed surfaces
/// rejected it while guest search/recommended loaded.
/// Returns the raw response text; throws on failure.
typedef WebsiteJsonFetcher =
    Future<String> Function({
      required String pageUrl,
      required String url,
      // §840: extra request headers the site's own XHR
      // carries (Kick's HAR sends x-app-platform: web on
      // every API call; without it the WebView fallback
      // was bot-checked exactly like plain HTTP).
      Map<String, String> headers,
      Map<String, String> seedCookies,
      // §1185 log amendment: Tumblr capture ready
      // with an empty cookie jar — its session can
      // live in Web Storage (Sheezy §1181 shape), so
      // a cookie-only seeded fetcher still ran guest.
      Map<String, String> seedWebStorage,
    });

WebsiteJsonFetcher? websiteJsonFetcher;

/// §915: runs a caller script inside the hidden web
/// session standing on [pageUrl]; the script answers
/// through `post(value)`. For players whose stream
/// only their own page can name (Anikoto megaplay:
/// getSources answers `enc` only, §898) — the page
/// loads its player exactly as in the §852 window,
/// and the script reads the HLS the player itself
/// requested, so the integrated stage can play it.
/// §902 silence still applies: the hidden page never
/// sounds. Throws on failure.
typedef WebsitePageScriptRunner =
    Future<String> Function({
      required String pageUrl,
      required String script,
      // §1070: desktop only — wait for the page load
      // to finish before running, like the mobile
      // executor's onPageFinished gate. Default keeps
      // the §920 start-while-loading probes untouched.
      bool waitForLoad,
      // §1339: caller script budget. Null keeps the
      // executor default; a caller naming a longer
      // probe (Hanime 90 s) must reach the executor,
      // not die on its hardcoded 40 s (class §1316).
      Duration? timeout,
      Map<String, String> seedCookies,
      // §1191: Itaku like/Favorites still refused on PC
      // after §1161 cookie seeding — its SPA token can
      // live in Web Storage (Sheezy §1181 / Tumblr
      // §1185 shape), so a cookie-only seeded script
      // runner still ran guest. Seed storage too.
      Map<String, String> seedWebStorage,
    });

WebsitePageScriptRunner? websitePageScriptRunner;

/// §1350 (Okami 2026-12-31 21:03 CST PC, build
/// §1322–§1343: «sigue sin reproducirse bien
/// hanime», fallback window dead poster again):
/// the §1070 warm second Hanime probe was never
/// warm — the page-script runner always navigates,
/// so attempt 1 reloaded the episode page,
/// poster and preroll back up, handshake state
/// gone, and the same 24 s probe died the same
/// way into the §852 window. This runner runs
/// the script on the page the hidden session
/// already stands on when it is that page (no
/// reload, preroll/handshake state kept), and
/// navigates normally otherwise. Separate from
/// [WebsitePageScriptRunner] so its many test
/// fakes keep their shape.
typedef WebsiteStandingPageScriptRunner =
    Future<String> Function({
      required String pageUrl,
      required String script,
      Duration? timeout,
    });

WebsiteStandingPageScriptRunner? websiteStandingPageScriptRunner;

/// Posts [body] as JSON to [url] from inside the hidden
/// WebView, standing on [pageUrl] (§312 FANBOX like/follow).
/// This is the write twin of [WebsiteJsonFetcher]: the
/// browser's live cookie store carries the website session
/// even when the saved identity headers missed that
/// service's cookie, so a signed read can load while a
/// Dio-only write still claims there is no session.
/// When [csrfTokenFromPage] is true, the executor reads a
/// `csrfToken` embedded in the page and sends it as
/// `x-csrf-token` without exposing it to Dart. Returns the
/// raw response text; throws on failure.
typedef WebsiteJsonPoster =
    Future<String> Function({
      required String pageUrl,
      required String url,
      required String body,
      bool csrfTokenFromPage,
      // §892: extra request headers the site's own
      // XHR carries (YouTube Innertube sends
      // x-goog-authuser / x-origin /
      // x-youtube-bootstrap-logged-in on every call,
      // HAR 2026-12-21; without them the poster read
      // loggedOut on device even signed in).
      Map<String, String> headers,
      Map<String, String> seedCookies,
      // §1206: Pixiv like still bot-checked on PC
      // after §1139/§1161 cookie seeding — the poster
      // was the one hidden runner with no Web Storage
      // seeding (reader §1181, fetcher §1185, script
      // runner §1191 all gained it), so a session
      // living in storage ran the write guest.
      Map<String, String> seedWebStorage,
    });

WebsiteJsonPoster? websiteJsonPoster;

/// §902 (Okami 2026-12-21 23:58-00:00 CST, desktop:
/// «tiktok reproduce audio sin que nada este abierto»
/// / «Creo que es la websesion de fondo»): the hidden
/// web session stands on real site pages (TikTok
/// /foryou for its API XHR, YouTube/Kick/Twitch
/// likewise) and those pages autoplay video WITH
/// SOUND in a window nobody sees, which then stays
/// alive idle — ghost audio on Home, Linux media
/// controls naming the page. The hidden session is a
/// transport, never a player: every media element in
/// it is muted and paused, new ones included, and
/// play() is neutralised for the life of the page.
/// Fetch/XHR/session behaviour is untouched.
const String hiddenWebSessionSilenceJs = r"""
(function(){
  if (window.__fluffyHiddenSilence) return;
  window.__fluffyHiddenSilence = true;
  var silence = function(){
    try {
      document.querySelectorAll('video, audio').forEach(function(v){
        try {
          v.muted = true; v.volume = 0;
          // §990 (Okami 2026-12-24 19:16 CST PC,
          // build §980-§987: «Hanime sigue sin
          // dejar»; 19:17 CST: «Debe haber algo
          // que este evitando que se reproduzca
          // y que se integre como las demas»):
          // the integrated sisters stand their
          // probe on an embed/player page whose
          // manifest mints on load, so pausing
          // every 500 ms never gated them.
          // Hanime alone stands on the full
          // episode page, where the preroll ad
          // gates the signed handshake: this
          // interval (and the MutationObserver)
          // paused the preroll within 500 ms of
          // every poster tap, it never finished
          // or skipped, and the main stream was
          // never minted. While a probe holds
          // __fluffyProbeMuted, media stays
          // muted at volume 0 (never sounds)
          // but is not paused, so the preroll
          // can complete muted like Android's.
          if (!window.__fluffyProbeMuted) v.pause();
        } catch(e) {}
      });
    } catch(e) {}
  };
  try {
    HTMLMediaElement.prototype.play = function(){
      try { this.muted = true; this.volume = 0; this.pause(); } catch(e) {}
      return Promise.resolve();
    };
  } catch(e) {}
  silence();
  try {
    new MutationObserver(silence).observe(
      document.documentElement,
      {childList: true, subtree: true});
  } catch(e) {}
  setInterval(silence, 500);
})();
""";

/// §928 (Okami 2026-12-23 09:42 CST, log PC
/// `2026-12-23-09-42-15-334.jsonl`): the Hentai
/// Haven probe leg died in ~385 ms with outcome
/// `failed` — not `none-*` (the probe never ran
/// long enough to name nothing) and not a named
/// stream mpv refused. Every caller swallowed the
/// exception into that one word, so the exported
/// log could not tell a window that never opened
/// from a script the page rejected. Classify the
/// transport failure into a stable log outcome
/// (no URLs, tokens or message bodies — the class
/// only) shared by every hidden-session leg:
/// AniPM, Anikoto, Hanime and Hentai Haven probes
/// and the desktop executor itself.
/// §931: sanitized detail for a javascript_error
/// leg — the class alone (failed-javascript) could
/// not tell a syntax rejection from a missing
/// bridge on megaplay.buzz (Okami 2026-12-23
/// 10:22 CST log). URLs and long token-shaped
/// runs are redacted, length bounded.
/// §1216 log amendment (Okami 2026-12-30 13:47 CST):
/// Derpibooru PhilomenaLike hidden leg seeded=5 died
/// failed-other in 786 ms, error=PlatformException,
/// while feed was ok signed-in. The headless runner
/// awaited evaluateJavaScript on an async script;
/// the plugin throws Unsupported result type for the
/// returned Promise even though the script keeps
/// running and answers via bridge (desktop window
/// already swallowed exactly this). Shared predicate
/// so both engines treat it as bridge-pending, never
/// as a dead leg; real JS errors still propagate.
bool isAsyncScriptResultError(Object error) {
  final String text = error.toString();
  // §1223 log amendment (Okami 2026-12-30 14:45 CST):
  // FurAffinity hidden leg seeded died failed-other in
  // ~110 ms, stage=run-script, detail PlatformException
  // (failed to evaluate javascript., Unsupported result
  // type) — the headless plugin's real code is not
  // javascript_error, so the §1216 predicate never
  // matched and the leg died before the bridge answer.
  // SessionDetect was ready a+b pageProof=true; Dio
  // signed-out 200. Accept both plugin spellings.
  // §1230 log (Okami 2026-12-30 15:52 CST): same
  // spelling killed Derpibooru PhilomenaLike fave
  // seeded=4, feed ok signed-in — not session/CSRF.
  // §1236 (Okami 2026-12-30 16:22 CST): Sheezy.Art
  // signed-in read on build §1190–§1221, same root;
  // its runner leg now also falls to the reader.
  return text.contains('Unsupported result type') &&
      (text.contains('javascript_error') ||
          text.contains('failed to evaluate javascript'));
}

String hiddenSessionJsErrorDetail(Object error) {
  String text = error.toString();
  text = text.replaceAll(RegExp(r'https?://\S+'), '<url>');
  text = text.replaceAll(RegExp(r'[A-Za-z0-9_\-]{32,}'), '<token>');
  text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  return text.length > 160 ? text.substring(0, 160) : text;
}

String hiddenSessionFailureOutcome(Object error) {
  if (error is TimeoutException) return 'failed-timeout';
  final String text = error.toString().toLowerCase();
  if (text.contains('browser_closed') ||
      text.contains('browser has closed') ||
      text.contains('window closed')) {
    return 'failed-browser-closed';
  }
  if (text.contains('javascript_error')) {
    return 'failed-javascript';
  }
  if (text.contains('already running')) return 'failed-pending';
  if (text.contains('bot check') && text.contains('did not complete')) {
    return 'failed-not-ready';
  }
  if (text.contains('webview2 runtime') ||
      text.contains('webkitgtk') ||
      text.contains('could not open its browser')) {
    return 'failed-no-runtime';
  }
  if (text.contains('needs an https') || text.contains('needs https')) {
    return 'failed-bad-url';
  }
  // §1140 (Okami 2026-12-28 11:39 CST, Tumblr PC):
  // fetchJson wraps `error:status:401` in an
  // UnsupportedError, so a dead saved session read as
  // failed-unsupported and hid that both legs were
  // simply unauthenticated. Name the status.
  final RegExpMatch? status = RegExp(r'status:(\d{3})').firstMatch(text);
  if (status != null) return 'failed-status-${status.group(1)}';
  if (error is UnsupportedError) return 'failed-unsupported';
  if (error is StateError) return 'failed-state';
  return 'failed-other';
}

/// §928: one hidden window and one queue per real
/// host. Callers passed the same site as
/// `toonkotsu.com`, `https://toonkotsu.com/` and
/// `https://toonkotsu.com` (all three in Okami's
/// 2026-12-23 log), so the executor kept parallel
/// windows and queues for one site — legs that
/// should serialize on one window raced in
/// separate ones. Normalize scheme/path/case away;
/// subdomains stay distinct hosts.
String hiddenSessionHostKey(String host) {
  final String trimmed = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri != null && uri.host.isNotEmpty) return uri.host;
  return trimmed.split('/').first;
}

/// §1161 (Okami 2026-12-29 13:54 CST: «todas las
/// fuentes que usan web sesión no dejan dar like en
/// pc»): stored website-session cookies parsed from
/// an identity Cookie header, to seed the hidden
/// session before a like/write leg. §1158 seeded only
/// the capture page; the desktop hidden window was
/// born guest, so every hidden like leg ran signed
/// out. Values never log.
Map<String, String> hiddenSeedCookies(Map<String, String>? headers) {
  // §1345 (Okami 2026-12-31 20:47 CST, PC build
  // §1322–§1343): nhentai SessionSave saved
  // access/refresh yet like/Favorites 401 in Dio
  // and hidden, token=unknown. §1329 duplicated-jar
  // class unswept here: last cookie-cased entry won
  // whole, so a stale `Cookie` row shadowed the
  // just-saved `cookie` jar (or vice versa). Merge
  // every cookie-cased entry, later entry wins per
  // name; first occurrence wins inside one entry
  // (§1164). Surrounding quotes a jar adds are not
  // part of the value (Pixiv normalize shape) — a
  // quoted access_token is no JWT and 401s as-is.
  final Map<String, String> out = {};
  for (final MapEntry<String, String> e in (headers ?? const {}).entries) {
    if (e.key.toLowerCase() != 'cookie') continue;
    final Set<String> seenInEntry = {};
    for (final String pair in e.value.split(';')) {
      final int i = pair.indexOf('=');
      if (i <= 0) continue;
      final String name = pair.substring(0, i).trim();
      String value = pair.substring(i + 1).trim();
      if (value.length >= 2 && value.startsWith('"') && value.endsWith('"')) {
        value = value.substring(1, value.length - 1).trim();
      }
      if (name.isEmpty || value.isEmpty) continue;
      if (!seenInEntry.add(name)) continue;
      out[name] = value;
    }
  }
  return out;
}

/// §1285 (Okami 2026-12-31 10:31 CST, PC build
/// §1266–§1275: «sheezy art y tumblr aun no
/// cargan», tras §1236/§1237): seed map without
/// Cloudflare transport cookies. §1278 proved a
/// stored cf_clearance minted in the sign-in
/// context answers a fresh bot check when seeded
/// into the hidden window; Sheezy's jar was only
/// cf_clearance (session in Web Storage, §1181)
/// and Tumblr seeded its whole 23-cookie jar.
/// Session/storage seed intact; the top-level
/// navigation mints its own clearance.
const Set<String> transportSeedCookieNames = {'cf_clearance', '__cf_bm'};

Map<String, String> hiddenSeedCookiesWithoutTransport(
  Map<String, String>? headers,
) =>
    hiddenSeedCookies(headers)
      ..removeWhere((name, value) => transportSeedCookieNames.contains(name));

/// §1161: site XHR write headers shared by Dio like
/// legs (Itaku §1159 pattern): Referer/Origin of the
/// site's own page, X-Requested-With, and the CSRF
/// cookie replayed as its header when the stored jar
/// carries one. Cookie itself stays explicit at the
/// call site (belt §984). Values never log; callers
/// log presence only.
Map<String, String> websiteWriteHeaders(
  Map<String, String>? headers, {
  required String referer,
  required String origin,
  List<String> csrfCookieNames = const ['csrftoken'],
  String csrfHeader = 'x-csrftoken',
}) {
  final Map<String, String> jar = hiddenSeedCookies(headers);
  String? csrf;
  for (final String name in csrfCookieNames) {
    csrf ??= jar[name];
  }
  return {
    'Referer': referer,
    'Origin': origin,
    'X-Requested-With': 'XMLHttpRequest',
    if (csrf != null && csrf.isNotEmpty) csrfHeader: csrf,
  };
}
