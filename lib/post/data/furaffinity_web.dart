/// Runs a FurAffinity fav toggle inside the hidden WebView when
/// Dio cannot — the fallback for the primary Dio path in
/// `PostClient` (see `furaffinity.dart` for why the plain `GET` is
/// primary: that is what the site's own button does, and what
/// Ceylo's and Rehtt's apps do).
///
/// The toggle itself is a `GET` to the `/fav/:id/?key=...` (or
/// `/unfav/:id/?key=...`) link scraped from the submission page, so
/// there is no CSRF token to read (FurAffinity pages have no
/// csrf-token meta tag — that is why the desktop executor needs a
/// `readyScript` instead of its usual CSRF wait). The hidden
/// browser navigates to the link itself, exactly like tapping the
/// site's own button: a top-level navigation completes a
/// Cloudflare JavaScript challenge that a `fetch` from the
/// previously loaded page cannot, and it does not depend on which
/// page the helper happens to be showing.
///
/// Mobile runs in the hidden embedded WebView mounted by
/// `PhilomenaWebViewHost` (which also mounts for FurAffinity
/// hosts); desktop runs in a hidden native browser window
/// ([PhilomenaDesktopWebExecutor]).

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/data/philomena_desktop.dart';
import 'package:e1547/post/data/philomena_web.dart';
import 'package:e1547/shared/shared.dart';

abstract final class FurAffinityWebExecutor {
  static final Logger _logger = Logger('FurAffinityWeb');

  /// §915 (Okami 2026-12-22 01:57 CST, §914 desktop:
  /// «Anipm sigue sin estar embeded»): Cloudflare's
  /// JavaScript-detection script
  /// (`/cdn-cgi/challenge-platform/scripts/jsd/main.js`,
  /// `__CF$cv$params`) is injected into *solved* pages
  /// too — the settlar embed page body in Okami's HAR
  /// carries it while playing fine — so a bare
  /// `challenge-platform` marker reads every solved
  /// page as still challenged. The §906 hidden-session
  /// leg then burned the full readiness wait twice
  /// (window creation + navigation, 30 s each) past
  /// its 25 s budget and always fell back to the §852
  /// window. This shared probe strips the JSD script
  /// path before looking for real interstitial
  /// markers; every hidden-session surface (desktop
  /// readiness, fav toggle, document read, JSON fetch)
  /// uses it, never a bare marker copy.
  static const String cloudflareChallengeJs =
      "(function(){var h=document.documentElement.innerHTML"
      ".toLowerCase().split('challenge-platform/scripts/jsd')"
      ".join('');return h.indexOf('challenge-platform')!==-1"
      "||h.indexOf('cf-challenge')!==-1"
      "||h.indexOf('_cf_chl')!==-1"
      "||document.title.toLowerCase()"
      ".indexOf('just a moment')!==-1;})()";

  /// Readiness probe for the desktop hidden window: the page is
  /// usable when it is not a Cloudflare challenge page. The
  /// challenge title is localized (`Just a moment...` in English,
  /// `Un instant…` in French), so the probe looks for the
  /// interstitial markers instead (§915: JSD script excluded).
  static const String desktopReadyScript =
      "$cloudflareChallengeJs ? 'NO' : 'YES'";

  /// Navigates the hidden WebView to [favUrl], performing the
  /// toggle like the site's own button. Throws a readable error
  /// when the navigation lands on a challenge or login page — the
  /// caller then re-reads the submission page to confirm the
  /// state, or surfaces the message.
  static Future<void> toggleFavorite({
    required String host,
    required String favUrl,
    Map<String, String> seedCookies = const {},
  }) async {
    String script(String post) =>
        '''
      (() => {
        const post = (value) => $post;
        const html = document.documentElement.innerHTML;
        if (location.pathname.startsWith('/login')) {
          post('error:login');
        } else if ($cloudflareChallengeJs) {
          post('error:challenge');
        } else {
          post('status:200');
        }
      })();
    ''';
    final String result;
    if (philomenaDesktopWebView) {
      result = await PhilomenaDesktopWebExecutor.navigateAndRun(
        host: host,
        url: favUrl,
        script: script(
          'window.desktopWebview.postMessage('
          "'${PhilomenaDesktopWebExecutor.channelName}', value)",
        ),
        readyScript: desktopReadyScript,
        seedCookies: seedCookies,
      );
    } else {
      result = await PhilomenaWebExecutor.navigateAndRun(
        favUrl,
        script('${PhilomenaWebExecutor.channelName}.postMessage(value)'),
        seedCookies: seedCookies,
      );
    }
    _logger.debug('Website fav toggle answered', {'result': result});
    _checkResult(result, favUrl);
  }

  /// GETs [url] from inside the hidden WebView (mobile) or hidden
  /// window (desktop) and returns the response HTML.
  ///
  /// The fallback for a FurAffinity read Dio cannot make: the
  /// hidden browser's cookies and Cloudflare clearance are live,
  /// so a read refused for a stale clearance may still work there
  /// (the FurClient transport idea: HTTP first, WebView as
  /// fallback). Reads only — the fav toggle keeps its own path,
  /// and uploads never go through the WebView.
  ///
  /// The read navigates the hidden browser to [url] with a
  /// top-level navigation and reads the loaded page itself: a
  /// `fetch` from the previously loaded page cannot complete a
  /// Cloudflare JavaScript challenge — the challenge intercepts
  /// the XHR — while a top-level navigation is exactly what the
  /// challenge needs. The navigation also refreshes the hidden
  /// browser's clearance, and the widget's `onPageFinished` sync
  /// applies it to the live Dio (see `PhilomenaWebView`), so a
  /// successful fallback cures Dio too.
  ///
  /// The result is the page HTML regardless of status: an expired
  /// session lands on the login page, which the caller parses like
  /// any other page (and reports as "not signed in"). Only a
  /// failed navigation throws.
  static Future<String> readDocument({
    required String host,
    required String url,
    Map<String, String> seedCookies = const {},
    Map<String, String> seedWebStorage = const {},
  }) async {
    final String result;
    if (philomenaDesktopWebView) {
      // §1223: desktop posted outerHTML at once — readiness
      // only proved not-challenge on a committed document,
      // so a challenge that then solved/reloaded, or a page
      // still settling after the apex -> www redirect, was
      // read as the interstitial/login shell. Poll past the
      // challenge like the mobile leg; real signed content
      // wins over lingering markers (§106), and a settled
      // login form answers honestly instead of burning the
      // whole wait.
      const String script =
          '''
        (async () => {
          const post = (value) => window.desktopWebview.postMessage('${PhilomenaDesktopWebExecutor.channelName}', value);
          const challenged = () => {
            const html = document.documentElement.innerHTML.toLowerCase();
            if (html.indexOf('loggedin_user_avatar') !== -1 ||
                html.indexOf('/controls/') !== -1 ||
                html.indexOf('/logout') !== -1 ||
                html.indexOf('story_container') !== -1 ||
                html.indexOf('pp-card') !== -1 ||
                html.indexOf('/comics/') !== -1 ||
                html.indexOf('/manga/') !== -1) {
              return false;
            }
            return $cloudflareChallengeJs;
          };
          try {
            for (let i = 0; i < 24 && challenged(); i++) {
              await new Promise((resolve) => setTimeout(resolve, 500));
            }
            post('html:' + document.documentElement.outerHTML);
          } catch (e) {
            post('error:' + e);
          }
        })();
      ''';
      result = await PhilomenaDesktopWebExecutor.navigateAndRun(
        host: host,
        url: url,
        script: script,
        readyScript: desktopReadyScript,
        seedCookies: seedCookies,
        seedWebStorage: seedWebStorage,
      );
    } else {
      // Poll past a bot challenge before reading: onPageFinished
      // fires for the challenge page itself, so reading at once
      // returned the interstitial and Fimfiction search failed
      // on the phone even though the WebView route ran
      // (2026-12-12). A managed challenge solves itself in a
      // few seconds and reloads into the real page; wait for
      // the markers to clear (bounded), then read. If it never
      // clears, the challenge HTML itself is returned and the
      // caller reports exactly that.
      const String script =
          '''
        (async () => {
          const post = (value) => ${PhilomenaWebExecutor.channelName}.postMessage(value);
          const challenged = () => {
            const html = document.documentElement.innerHTML.toLowerCase();
            // Real content wins over challenge markers
            // (§106): a solved Fimfiction search page still
            // carries the Turnstile/challenge-platform
            // script, so marker-only polling always burned
            // the full wait and, when the page reloaded
            // under the script, never posted at all.
            if (html.indexOf('story_container') !== -1 ||
                html.indexOf('browse_form') !== -1 ||
                html.indexOf('site-search') !== -1 ||
                // §837 ToonKotsu: a solved Latest/browse
                // page carries its flight payload and
                // cover host even while the challenge
                // script tag lingers; without these the
                // poll burned its full wait and the
                // reload under the script killed it.
                html.indexOf('img.toonkotsu.com') !== -1 ||
                // §1069 HentaiDB Manga: a solved /comics
                // page carries book links while the
                // challenge script lingers; without this
                // the poll burned its wait and the reload
                // killed the read (Failed Cloudflare on
                // device, Streaming home already loaded).
                html.indexOf('/comics/') !== -1 ||
                html.indexOf('/manga/') !== -1 ||
                // §1165 VerComicsPorno/VerMangaPorno: a
                // solved PanelPress listing carries
                // pp-card while the challenge script
                // lingers; without this the poll burned
                // its wait and the reload killed the
                // guest read («Vercomicsporno da error»).
                html.indexOf('pp-card') !== -1 ||
                html.indexOf('pp-comic-content') !== -1) {
              return false;
            }
            return $cloudflareChallengeJs;
          };
          try {
            for (let i = 0; i < 24 && challenged(); i++) {
              await new Promise((resolve) => setTimeout(resolve, 500));
            }
            post('html:' + document.documentElement.outerHTML);
          } catch (e) {
            post('error:' + e);
          }
        })();
      ''';
      result = await PhilomenaWebExecutor.navigateAndRun(
        url,
        script,
        timeout: const Duration(seconds: 20),
        seedCookies: seedCookies,
        seedWebStorage: seedWebStorage,
      );
    }
    _logger.debug('Website document read answered', {
      'url': url,
      'length': result.length,
    });
    return _checkDocumentResult(result, url);
  }

  /// Fetches [url] as JSON from inside the hidden WebView,
  /// standing on [pageUrl] (§304): the request is the
  /// site's own XHR — Origin/Referer of the page,
  /// `sec-fetch-mode: cors`, credentials included — the
  /// exact shape the FANBOX HARs prove for its signed
  /// surfaces (`creator.listFollowing`, `post.listHome`
  /// from www.fanbox.cc). Navigating top-level straight
  /// to the API document (the old §123 read) sends no
  /// Origin and navigate mode instead, which the signed
  /// endpoints rejected on the phone while guest
  /// search/recommended loaded. HTTPS only; the caller
  /// parses the raw text. A non-200 answer throws with
  /// its status, never a silent empty body.
  static Future<String> fetchJson({
    required String pageUrl,
    required String url,
    Map<String, String> headers = const {},
    Map<String, String> seedCookies = const {},
    Map<String, String> seedWebStorage = const {},
  }) async {
    final Uri? page = Uri.tryParse(pageUrl);
    final Uri? target = Uri.tryParse(url);
    if (page == null ||
        target == null ||
        page.scheme != 'https' ||
        target.scheme != 'https') {
      throw UnsupportedError('Website JSON fetch needs https URLs.');
    }
    String script(String post) =>
        '''
        (async () => {
          const post = (value) => $post;
          try {
            // §840: onPageFinished also fires for the bot
            // challenge page itself; fetching at once from
            // the interstitial is intercepted/403 (Kick
            // Home even guest, §827 fallback included).
            // Poll past the challenge like readDocument,
            // bounded; real content wins over lingering
            // challenge script markers (§106).
            const challenged = () => {
              const html = document.documentElement.innerHTML.toLowerCase();
              if (html.indexOf('story_container') !== -1 ||
                  html.indexOf('img.toonkotsu.com') !== -1 ||
                  // §1069: solved HentaiDB /comics page
                  // standing for its API fetch, as above.
                  html.indexOf('/comics/') !== -1 ||
                  html.indexOf('/manga/') !== -1 ||
                  html.indexOf('web.kick.com') !== -1 ||
                  html.indexOf('__next_data__') !== -1) {
                return false;
              }
              return $cloudflareChallengeJs;
            };
            for (let i = 0; i < 24 && challenged(); i++) {
              await new Promise((resolve) => setTimeout(resolve, 500));
            }
            const res = await fetch(${jsonEncode(url)}, {
              credentials: 'include',
              headers: Object.assign(
                {'accept': 'application/json, text/plain, */*'},
                ${jsonEncode(headers)},
              ),
            });
            const text = await res.text();
            post(res.ok ? 'json:' + text : 'error:status:' + res.status);
          } catch (e) {
            post('error:' + e);
          }
        })();
      ''';
    final String result;
    if (philomenaDesktopWebView) {
      result = await PhilomenaDesktopWebExecutor.navigateAndRun(
        host: page.host,
        url: pageUrl,
        script: script(
          "window.desktopWebview.postMessage("
          "'${PhilomenaDesktopWebExecutor.channelName}', value)",
        ),
        readyScript: desktopReadyScript,
        // §920: the script polls past the challenge
        // itself and the fetch only needs the page
        // origin — waiting for the page's ad/tracker
        // tail to finish loading was pure open latency.
        waitForLoad: false,
        seedCookies: seedCookies,
        seedWebStorage: seedWebStorage,
      );
    } else {
      result = await PhilomenaWebExecutor.navigateAndRun(
        pageUrl,
        script('${PhilomenaWebExecutor.channelName}.postMessage(value)'),
        timeout: const Duration(seconds: 20),
        seedCookies: seedCookies,
        seedWebStorage: seedWebStorage,
      );
    }
    _logger.debug('Website JSON fetch answered', {
      'url': url,
      'length': result.length,
    });
    if (result.startsWith('json:')) return result.substring('json:'.length);
    throw UnsupportedError(
      'Website JSON fetch failed for $url '
      '(${result.startsWith('error:') ? result.substring(6) : result}).',
    );
  }

  /// §915: runs [script] inside the hidden session
  /// standing on [pageUrl] (top-level navigation, so
  /// a Cloudflare challenge completes like the visible
  /// window's); the script answers via `post(value)`.
  /// Desktop readiness is the §915 probe — a solved
  /// page carrying Cloudflare's JSD script is ready.
  /// §1350: [runPageScript] on the page the hidden
  /// session already stands on, no reload (Hanime
  /// warm second probe, §1070 shape for real).
  static Future<String> runStandingPageScript({
    required String pageUrl,
    required String script,
    Duration? timeout,
  }) => runPageScript(
    pageUrl: pageUrl,
    script: script,
    timeout: timeout,
    reuseStandingPage: true,
  );

  static Future<String> runPageScript({
    required String pageUrl,
    required String script,
    bool waitForLoad = false,
    Duration? timeout,
    Map<String, String> seedCookies = const {},
    Map<String, String> seedWebStorage = const {},
    bool reuseStandingPage = false,
  }) async {
    final Uri? page = Uri.tryParse(pageUrl);
    if (page == null || page.scheme != 'https') {
      throw UnsupportedError('Website page script needs an https URL.');
    }
    // §931 (Okami 2026-12-23 10:22 CST log PC,
    // Anikoto megaplay.buzz: hidden-web-session
    // failed-javascript in ~1 s, twice): the
    // evaluate completion value was the async
    // IIFE's Promise, which WebKitGTK reports as
    // javascript_error with a message the
    // §915 'Unsupported result type' swallow does
    // not match on every page. Complete with a
    // plain string instead, guard post itself
    // (a page where the bridge is missing must
    // not reject the probe), and swallow the
    // IIFE rejection — the answer rides post().
    String wrap(String post) =>
        '''
        (async () => {
          const post = (value) => {
            // §948 (Okami 2026-12-24 04:17 CST log PC:
            // HanimeIntegrated failed-timeout run-script
            // 41.5 s fallback-window, Haven/AniPM/
            // Anikoto stream; repeated js error
            // window.desktopWebview.postMessage
            // undefined): on a fresh window the bridge
            // injects after the script starts, so a
            // probe answer posted before it landed was
            // swallowed and the leg burned its whole
            // timeout. Queue the answer until the
            // bridge exists (bounded ~10 s).
            try { $post; return; } catch (e) {}
            let n = 0;
            const t = setInterval(() => {
              try { $post; clearInterval(t); }
              catch (e) { if (++n > 100) clearInterval(t); }
            }, 100);
          };
          try {
            $script
          } catch (e) {
            post('error:' + e);
          }
        })().catch(() => {});
        'ok';
      ''';
    final String result;
    if (philomenaDesktopWebView) {
      result = await PhilomenaDesktopWebExecutor.navigateAndRun(
        host: page.host,
        url: pageUrl,
        script: wrap(
          "window.desktopWebview.postMessage("
          "'${PhilomenaDesktopWebExecutor.channelName}', value)",
        ),
        readyScript: desktopReadyScript,
        timeout: timeout ?? const Duration(seconds: 40),
        // §920: stream probes poll for the playlist
        // themselves; start them as soon as the DOM is
        // parsed instead of after the full page load.
        // §1070: Hanime opts into the finished load —
        // the Android leg that plays integrated waits
        // onPageFinished before probing, and on PC the
        // early probe tapped a poster whose player had
        // not mounted yet, then fell to the §852
        // window stuck on that same thumbnail.
        waitForLoad: waitForLoad,
        seedCookies: seedCookies,
        seedWebStorage: seedWebStorage,
        reuseStandingPage: reuseStandingPage,
      );
    } else {
      result = await PhilomenaWebExecutor.navigateAndRun(
        pageUrl,
        wrap('${PhilomenaWebExecutor.channelName}.postMessage(value)'),
        timeout: timeout ?? const Duration(seconds: 40),
        seedCookies: seedCookies,
        seedWebStorage: seedWebStorage,
        reuseStandingPage: reuseStandingPage,
      );
    }
    // §922: a probe's `error:<outcome>` post is its
    // answer, not a transport failure — throwing it
    // here turned every no-stream/session-modal
    // outcome into «failed» in the integrated logs
    // (§917/§918), hiding which leg actually ran.
    // Callers parse stream:/error: themselves.
    return result;
  }

  /// Posts [body] as JSON to [url] from inside the hidden
  /// WebView, standing on [pageUrl] (§312). The write twin
  /// of [fetchJson]: credentials come from the browser's
  /// live cookie store, and a page-embedded `csrfToken`
  /// is read and sent inside the page when requested, so
  /// neither cookie nor token ever reaches Dart/logs.
  /// HTTPS only; a non-200 answer throws with its status.
  static Future<String> postJson({
    required String pageUrl,
    required String url,
    required String body,
    bool csrfTokenFromPage = false,
    // §892: site XHR headers (YouTube Innertube),
    // merged over the defaults below.
    Map<String, String> headers = const {},
    Map<String, String> seedCookies = const {},
    // §1206: seed saved Web Storage like every other
    // hidden runner (see WebsiteJsonPoster).
    Map<String, String> seedWebStorage = const {},
  }) async {
    final Uri? page = Uri.tryParse(pageUrl);
    final Uri? target = Uri.tryParse(url);
    if (page == null ||
        target == null ||
        page.scheme != 'https' ||
        target.scheme != 'https') {
      throw UnsupportedError('Website JSON post needs https URLs.');
    }
    String script(String post) =>
        '''
        (async () => {
          const post = (value) => $post;
          try {
            // §1206 (Okami 2026-12-30 13:10 CST, PC:
            // «Sigue dando error pixiv al dar like»,
            // bot check snackbar): postJson fetched at
            // once from whatever page had loaded —
            // fetchJson polls past the bot challenge
            // (§840) but the write twin never did, so
            // standing on the interstitial the CSRF
            // read missed (error:csrf) or the POST
            // itself was challenged, and the Dio bot
            // check error resurfaced. Poll bounded
            // like fetchJson; a page already carrying
            // its CSRF token is real content and wins
            // over lingering challenge markers (§106).
            const csrfOf = () => {
              const html = document.documentElement.innerHTML;
              // §1288: Pixiv carries its token as
              // api.token in __NEXT_DATA__ (§937),
              // not csrfToken/meta — the hidden write
              // leg read only the latter, so it died
              // error:csrf and the like never
              // registered. Read every embedding.
              // §1313: escaped-quote capture needs four
              // backslashes in Dart source (Tumblr shape)
              // or Dart eats a pair and WebKit gets an
              // unterminated regex; like never posts.
              const match = html.match(/"api"\\s*:\\s*\{[^}]*"token"\\s*:\\s*"([^"]+)"/) ||
                html.match(/\\\\"api\\\\"\\s*:\\s*\{[^}]*\\\\"token\\\\"\\s*:\\s*\\\\"([^\"\\\\]+)/) ||
                html.match(/"csrfToken"\\s*:\\s*"([^"]+)"/) ||
                html.match(/&quot;csrfToken&quot;\\s*:\\s*&quot;([^&]+)&quot;/) ||
                html.match(/name=["']csrf-token["'][^>]*content=["']([^"']+)["']/i) ||
                html.match(/content=["']([^"']+)["'][^>]*name=["']csrf-token["']/i);
              return match ? match[1] : null;
            };
            const challenged = () => {
              if (csrfOf()) return false;
              return $cloudflareChallengeJs;
            };
            // §1355 (Okami 2027-01-01 02:41 CST, Android
            // build §1344–§1351, PixivLike csrf
            // challenge-page then hidden failed-timeout
            // both attempts): challenge poll (12 s) and
            // csrf poll (12 s) ran sequentially inside a
            // 20 s mobile executor budget, and the fetch
            // itself was unbounded — the leg died by
            // timeout before posting. One shared poll
            // deadline covers both waits.
            const needCsrf = ${csrfTokenFromPage ? 'true' : 'false'};
            for (let i = 0; i < 40; i++) {
              if (!challenged() && (!needCsrf || csrfOf())) break;
              await new Promise((resolve) => setTimeout(resolve, 500));
            }
            const headers = {
              'accept': 'application/json, text/plain, */*',
              'content-type': 'application/json',
              ...${jsonEncode(headers)},
            };
            if (${csrfTokenFromPage ? 'true' : 'false'}) {
              // §1206: token can land after challenge
              // clears (SPA hydration); wait bounded.
              const token = csrfOf();
              if (!token) {
                post('error:csrf');
                return;
              }
              headers['x-csrf-token'] = token;
            }
            const controller = new AbortController();
            const abortTimer = setTimeout(
              () => controller.abort(), 12000);
            let res;
            try {
              res = await fetch(${jsonEncode(url)}, {
                method: 'POST',
                credentials: 'include',
                headers: headers,
                body: ${jsonEncode(body)},
                signal: controller.signal,
              });
            } finally {
              clearTimeout(abortTimer);
            }
            const text = await res.text();
            post(res.ok ? 'json:' + text : 'error:status:' + res.status);
          } catch (e) {
            post('error:' + e);
          }
        })();
      ''';
    final String result;
    if (philomenaDesktopWebView) {
      result = await PhilomenaDesktopWebExecutor.navigateAndRun(
        host: page.host,
        url: pageUrl,
        script: script(
          "window.desktopWebview.postMessage("
          "'${PhilomenaDesktopWebExecutor.channelName}', value)",
        ),
        readyScript: desktopReadyScript,
        // §1355: named budget reaches the executor
        // (class §1339/§1354), caller waits beyond it.
        timeout: const Duration(seconds: 45),
        seedCookies: seedCookies,
        seedWebStorage: seedWebStorage,
      );
    } else {
      result = await PhilomenaWebExecutor.navigateAndRun(
        pageUrl,
        script('${PhilomenaWebExecutor.channelName}.postMessage(value)'),
        timeout: const Duration(seconds: 45),
        seedCookies: seedCookies,
        seedWebStorage: seedWebStorage,
      );
    }
    _logger.debug('Website JSON post answered', {
      'url': url,
      'length': result.length,
    });
    if (result.startsWith('json:')) return result.substring('json:'.length);
    throw UnsupportedError(
      'Website JSON post failed for $url '
      '(${result.startsWith('error:') ? result.substring(6) : result}).',
    );
  }

  static String _checkDocumentResult(String result, String url) {
    if (result.startsWith('html:')) return result.substring('html:'.length);
    if (result.startsWith('error:')) {
      throw UnsupportedError(
        'FurAffinity did not answer the website read for $url '
        '(${result.substring('error:'.length)}).',
      );
    }
    throw UnsupportedError('Website document read failed ($result).');
  }

  static void _checkResult(String result, String favUrl) {
    if (result == 'error:challenge') {
      throw FurAffinityChallengeException.forPath(favUrl);
    }
    if (result == 'error:login') {
      throw FurAffinitySignedOutException(
        requestOptions: RequestOptions(path: favUrl),
      );
    }
    if (result.startsWith('status:')) {
      final int status = int.tryParse(result.substring('status:'.length)) ?? 0;
      if (status >= 200 && status < 300) return;
      if (status == 403) {
        throw FurAffinityChallengeException.forPath(favUrl);
      }
      throw UnsupportedError(
        'FurAffinity answered the fav toggle with status $status.',
      );
    }
    throw UnsupportedError('Website fav toggle failed ($result).');
  }
}
