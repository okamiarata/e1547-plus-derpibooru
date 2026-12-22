/// Registry for reading a page through the app's hidden WebView
/// (a real browser) when plain HTTP is walled off (403/bot
/// check) — the FurAffinity fallback pattern, shared with
/// db.fursuit.me and Reddit as their last-try transport.
///
/// The data layer cannot import the WebView executor (it lives
/// with the post layer / widget tree), so the host widget
/// registers the reader here.
typedef WebsiteDocumentReader =
    Future<String> Function({required String host, required String url});

WebsiteDocumentReader? websiteDocumentReader;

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
    Future<String> Function({required String pageUrl, required String script});

WebsitePageScriptRunner? websitePageScriptRunner;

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
        try { v.muted = true; v.volume = 0; v.pause(); } catch(e) {}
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
