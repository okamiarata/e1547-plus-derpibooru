import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/data/philomena_web.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/services.dart';
import 'package:webkit_webview/webkit_webview.dart' as wk;

// §1266: write script + retry helpers moved to shared
// philomena.dart so Android runs the same seeded leg.
export 'package:e1547/shared/data/philomena.dart'
    show
        philomenaWriteRetryFullSeed,
        philomenaWriteRetryFullSeedOnThrow,
        philomenaWriteScript;

/// Runs Philomena website writes (fave/vote) on desktop inside a
/// hidden native browser window instead of Dio — the desktop twin of
/// [PhilomenaWebExecutor] (mobile).
///
/// `webview_flutter` has no Windows or Linux implementation, so the
/// mobile hidden widget cannot exist on desktop. This executor uses
/// `desktop_webview_window` instead (WebView2 on Windows, WebKitGTK
/// on Linux): a separate native window, created hidden
/// (`openHidden: true`), which is a real browser just like the
/// mobile WebView, so the site's own JavaScript `fetch` works there
/// and Dio's Anubis problem does not apply. The window is created
/// lazily on the first write for a host (nothing loads, and no data
/// is used, until the first heart or vote tap), one per Philomena
/// host, and it stays alive — idle — for the rest of the app run.
///
/// The result protocol is the same as the mobile executor's: scripts
/// post `'status:<n>'`, `'no-csrf'`, `'redirected'` or `'error:...'`
/// through the [channelName] bridge (`window.desktopWebview`
/// instead of the mobile `JavaScriptChannel`), and [write] maps
/// them to success or a clear `UnsupportedError`.
///
/// Two things the PoC (`okamiarata/dww-poc`, 2026-12-02) proved
/// about this engine: the window runs JavaScript and the site's
/// `fetch` (200), and all windows share one cookie store — so the
/// hidden window loads already signed in once the website session
/// was captured in the visible sign-in window. What the PoC could
/// NOT prove: the bot challenge. In the CI test environment
/// (datacenter IP, virtual display, no GPU) Cloudflare's "Just a
/// moment..." challenge never completes, so the page never reaches
/// Anubis or the site itself and no CSRF token ever appears — the
/// writes then fail with the session message below. On a real
/// machine (residential IP, real display) the challenge is expected
/// to complete, but that is only proven by testing on one.

/// §1310 (Okami 2026-12-31 14:33 CST, PC build
/// §1300–§1309 log «Tmohentai»: Home Dio ok, then
/// Favorites nav hidden attempts seeded=7/8 both
/// died run-script at the runner's internal 40 s,
/// Dio /favoritos 404 and a third hidden timeout):
/// the headless readiness probe only excluded
/// readyState=loading, so the blank pre-navigation
/// document (readyState complete, no challenge
/// markers) answered YES at once, the script ran
/// there and the real navigation destroyed its
/// context before post() — the §1191 class, whose
/// guard never required a committed document on
/// the target host. Readiness now requires an
/// https document on the host (or its www/sub
/// twin) before the caller's probe counts. Shared
/// by every seeded headless leg (TMOHentai,
/// MyGallery §1306/§1307 same 40 s deaths).
String hiddenHeadlessReadyProbe(String host, String? readyScript) {
  final String baseProbe =
      readyScript ??
      "document.querySelector('meta[name=\"csrf-token\"]') "
          "? 'YES' : 'NO'";
  final String bare = host.startsWith('www.') ? host.substring(4) : host;
  return "document.readyState === 'loading' || "
      "location.protocol !== 'https:' || "
      "!(location.hostname === '$bare' || "
      "location.hostname === 'www.$bare' || "
      "location.hostname.endsWith('.$bare')) "
      "? 'NO' : ($baseProbe)";
}

/// §1344 (Okami 2026-12-31 20:45 CST, PC build
/// §1322–§1343 log, seguimiento mañana): HentaiDB
/// Parodies still empty — categories tags=1131
/// parodies=0 parodyBooks=0, enrich-hidden ok
/// paths=60 rows=0 with the hidden leg answering
/// in 10–30 ms, api-hidden error status=null in
/// 12–19 ms on every reused-window leg, while the
/// fresh-window leg took 4435 ms and answered ok.
/// 60 detail fetches cannot finish in 17 ms: on a
/// reused window _navigateAndRun launched the
/// standing URL again, _waitForUrl returned at
/// once because the old document already carried
/// that URL, the readiness probe passed on the old
/// document, and the script's fetches started in
/// a context the committing reload then destroyed
/// — every fetch aborted, rows all empty, and the
/// batch still posted outcome=ok. The old document
/// is now stamped before launch and the leg waits
/// until the stamp is gone (a new document has
/// committed) before readiness/script; a launch
/// that never commits (bfcache/no-op) times out
/// bounded and the readiness gate still decides.
String hiddenNavStampJs(String token) =>
    "window.__fluffyNavStamp = '$token'; 'stamped'";

String hiddenNavProbeJs(String token) =>
    "window.__fluffyNavStamp === '$token' ? 'old' : 'new'";

bool hiddenNavCommitted(Object? result) => result == 'new' || result == '"new"';

class PhilomenaDesktopWebExecutor {
  // Concurrent operations queue instead of failing, like the
  // mobile executor: rejecting the second one surfaced the
  // original challenge error on every racing section.
  // §920 (Okami 2026-12-22 10:13 CST, §918 desktop: «Y en
  // general siento que estan tardando mas en abrir los
  // videos, no se si es la app o el internet»): the queue
  // was one global line for every host, so opening a video
  // whose integrated route stands in this hidden session
  // (§915-§918 probes) waited behind whatever unrelated
  // source load, subtitle probe or fav toggle was already
  // navigating — each leg can take tens of seconds, and
  // the stage showed nothing until its turn came. The
  // window is already one per host with its own pending
  // slot, so the queue is per host too: same-host work
  // still serializes on its window, other hosts run in
  // parallel in theirs.
  static final Map<String, SequentialQueue> _queues = {};

  // §928: one queue/window per real host — callers
  // passed `toonkotsu.com` and
  // `https://toonkotsu.com/` for the same site
  // (Okami's 2026-12-23 log), splitting both.
  static SequentialQueue _queueFor(String host) =>
      _queues.putIfAbsent(hiddenSessionHostKey(host), SequentialQueue.new);

  static final Map<String, _DesktopWebview> _webviews = {};

  // §1335 (Okami 2026-12-31 19:32 CST): «por que el webview
  // integrado aparece en los logs como philomenadesktopweb si la
  // app se llama fluffyhoofs». This executor was born for
  // Philomena writes (Derpibooru family) and was later reused as
  // the generic hidden web session for every source, so its log
  // name kept saying Philomena on nhentai/PawPalz/etc. lines.
  // The logger now names the app; class/file/channel names stay
  // (internal only, renaming them is churn with no log gain).
  // `Philomena`/`PhilomenaLike` loggers stay: those really are
  // the Philomena sources.
  static final Logger _logger = Logger('FluffyHoofsDesktopWeb');

  /// The name of the JavaScript bridge channel the hidden window
  /// uses to post write results back. Must match the mobile
  /// executor's channel ([PhilomenaWebExecutor.channelName]) — the
  /// same result protocol, only the bridge differs
  /// (`window.desktopWebview.postMessage` instead of the mobile
  /// `JavaScriptChannel`).
  static const String channelName = 'PhilomenaWebResult';

  /// §1350 (Okami 2026-12-31 21:06 CST PC log:
  /// HanimeIntegrated attempts=2 failed-timeout):
  /// every evaluateJavaScript here was unbounded —
  /// one hanging evaluate (async probe result on
  /// WebKitGTK, busy episode page) meant the
  /// pending timeout never started, the caller
  /// race abandoned attempt 0, and attempt 1
  /// queued behind it on the host queue and timed
  /// out the same way. Bound every evaluate; a
  /// timed-out script evaluate still awaits the
  /// bridge answer in _runScript.
  static Future<Object?> _evaluate(
    Webview webview,
    String script, {
    Duration timeout = const Duration(seconds: 10),
  }) => webview.evaluateJavaScript(script).timeout(timeout);

  /// The hidden window for [host], creating it (and waiting for its
  /// page to load and its bot challenge to clear) on first use.
  ///
  /// [readyScript] replaces the default readiness probe (the CSRF
  /// meta tag) for sites without one — FurAffinity pages have no
  /// csrf-token meta, so its probe answers 'YES' when the page
  /// loaded and has no challenge marker.
  static Future<_DesktopWebview> _ensureWebview(
    String host, {
    String? readyScript,
    String? initialUrl,
    bool waitForLoad = true,
  }) async {
    host = hiddenSessionHostKey(host);
    final _DesktopWebview? existing = _webviews[host];
    if (existing != null) return existing;
    // On Windows this checks the WebView2 runtime is installed at
    // all; on Linux it always returns true (the plugin has no such
    // check there — a missing WebKitGTK instead fails `create`
    // below, which is caught and reworded there).
    if (!await WebviewWindow.isWebviewAvailable()) {
      throw UnsupportedError(
        'The WebView2 runtime is not installed on this computer, so '
        'the website helper cannot run. Install "Microsoft Edge '
        'WebView2 Runtime" from Microsoft and try again.',
      );
    }
    final String userDataFolder =
        await philomenaDesktopWebView2UserDataFolder();
    final Webview webview;
    try {
      webview = await WebviewWindow.create(
        configuration: CreateConfiguration(
          title: 'e1547 website helper',
          openHidden: true,
          windows: WindowsWebviewOptions(userDataFolder: userDataFolder),
        ),
      );
    } on Object catch (e) {
      throw UnsupportedError(
        'The website helper could not open its browser window ($e). '
        'On Linux this usually means WebKitGTK is missing: install '
        'libwebkit2gtk-4.1-0 for your distribution and try again.',
      );
    }
    final _DesktopWebview entry = _DesktopWebview(webview);
    _webviews[host] = entry;
    webview.addJavaScriptHandler(channelName, (Object? data, String origin) {
      if (data is String) {
        entry.deliverResult(data);
      }
    });
    webview.onClose.then((_) {
      _webviews.remove(host);
      entry.failPending(StateError('Hidden Philomena browser window closed.'));
    });
    // §920: a caller that is about to navigate anyway
    // (navigateAndRun) creates the window straight on its
    // target page — launching the host home first and
    // waiting for it, only to navigate away at once, was
    // a whole extra page load on the first video opened
    // per host.
    try {
      await webview.launch(initialUrl ?? normalizeHostUrl(host));
    } on Object {
      // §928: the entry was registered before launch;
      // a launch that throws (window died opening)
      // left a poisoned entry every later leg for
      // this host reused and failed on at once.
      // Drop it so the next leg creates a fresh
      // window instead of inheriting the corpse.
      _webviews.remove(host);
      unawaited(webview.close().then((_) {}, onError: (Object _) {}));
      rethrow;
    }
    // §902: hidden session never sounds (autoplay page).
    unawaited(
      webview
          .evaluateJavaScript(hiddenWebSessionSilenceJs)
          .then((_) {}, onError: (Object _) {}),
    );
    entry.ready = await _waitForCsrf(
      webview,
      readyScript: readyScript,
      waitForLoad: waitForLoad,
    );
    return entry;
  }

  /// Waits for the page to finish loading, then for the readiness
  /// probe to answer 'YES'. By default the probe is the CSRF meta
  /// tag (a bot-challenge page has none); [readyScript] replaces it
  /// for sites without one — FurAffinity pages have no csrf-token
  /// meta, so its probe answers 'YES' when the page loaded and has
  /// no challenge marker. The challenge takes a few seconds on a
  /// real machine; waits up to 30 s, then gives up — the write then
  /// fails fast with the session message instead of hanging on a
  /// helper that can never become ready.
  static Future<bool> _waitForCsrf(
    Webview webview, {
    String? readyScript,
    bool waitForLoad = true,
  }) async {
    // §920: with waitForLoad false (the video stream
    // probes and JSON fetches, whose scripts poll for
    // their own content), probe while the page is still
    // loading instead of waiting for navigationState to
    // settle first. An episode page keeps «loading»
    // through ads, trackers and the player itself —
    // often the whole open-video wait — while the DOM
    // the script needs (and the challenge verdict) is
    // ready far earlier. The readyState guard keeps a
    // blank just-committed document (which reads as
    // «no challenge» = YES) from answering early.
    // Callers whose script reads the finished page at
    // once (document read, fav toggle) keep waiting for
    // the load, as before. Either way the probe sleep
    // drops from 2 s to 500 ms: a page that became
    // ready just after a probe paid almost 2 s more.
    // §1356 (Okami 2027-01-01 09:20 CST PC, build
    // §1344–§1351: «En pc sigue reproduciendo mal
    // hanime», log failed-timeout attempts=2):
    // Hanime is the waitForLoad probe — load phase
    // 30 s + probe phase 30 s burned the caller
    // race (script budget + 20 s) before the probe
    // ever ran, the abandoned leg kept the host
    // queue, and the standing warm attempt timed
    // out queued behind it. Readiness is capped
    // (10 s load + 20 s probe) and the probe keeps
    // its readyState guard either way, so the
    // script always starts inside its budget.
    if (waitForLoad) {
      for (var i = 0; i < 20; i++) {
        try {
          if (!webview.navigationState.value.isLoading) break;
        } on Object catch (_) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
    final String baseProbe =
        readyScript ??
        "document.querySelector('meta[name=\"csrf-token\"]') "
            "? 'YES' : 'NO'";
    final String probe =
        "document.readyState === 'loading' ? 'NO' : ($baseProbe)";
    for (var i = 0; i < 40; i++) {
      try {
        final Object? result = await _evaluate(webview, probe);
        if (result == 'YES') return true;
      } on Object catch (_) {
        // The page is still loading (or the window closed): keep
        // waiting for the load to settle.
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    return false;
  }

  /// One quick check for the readiness probe, for a window that
  /// already exists but was not ready yet (its challenge may have
  /// completed since the last attempt).
  static Future<bool> _hasCsrf(Webview webview, {String? readyScript}) async {
    try {
      final Object? result = await _evaluate(
        webview,
        readyScript ??
            "document.querySelector('meta[name=\"csrf-token\"]') "
                "? 'YES' : 'NO'",
      );
      return result == 'YES';
    } on Object catch (_) {
      return false;
    }
  }

  /// Runs [script] in the hidden window for [host] and returns the
  /// string the script posts back through the [channelName] bridge.
  ///
  /// [readyScript] replaces the default readiness probe (see
  /// [_ensureWebview]) for sites without a CSRF meta tag.
  ///
  /// `evaluateJavaScript` throws for async scripts: the script
  /// returns a Promise, and the plugin cannot serialize that result
  /// (`PlatformException(javascript_error, Unsupported result type)`,
  /// verified in the dww-poc on Linux, 2026-12-02) — even though the
  /// script keeps running in the page and its answer still arrives
  /// through the bridge. So that specific error is swallowed here
  /// and the bridge answer below is awaited; any other error (the
  /// window closed, a bad script) is real and is rethrown.
  static Future<String> run({
    required String host,
    required String script,
    String? readyScript,
    Duration timeout = const Duration(seconds: 30),
  }) => _queueFor(host).run(
    () => _run(
      host: host,
      script: script,
      readyScript: readyScript,
      timeout: timeout,
    ),
  );

  static Future<String> _run({
    required String host,
    required String script,
    String? readyScript,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    if (!philomenaDesktopWebView) {
      throw UnsupportedError(
        'The desktop website helper only runs on Windows and Linux.',
      );
    }
    host = hiddenSessionHostKey(host);
    final Stopwatch watch = Stopwatch()..start();
    final bool existed = _webviews.containsKey(host);
    String stage = 'ensure-window';
    try {
      final _DesktopWebview entry = await _ensureWebview(
        host,
        readyScript: readyScript,
      );
      if (entry.pending != null) {
        throw StateError('A website write is already running.');
      }
      stage = 'readiness';
      if (!entry.ready) {
        entry.ready = await _hasCsrf(entry.webview, readyScript: readyScript);
      }
      if (!entry.ready) {
        throw UnsupportedError(
          'The website helper could not load the site — the bot check '
          'did not complete, so there is no page to run the action in. '
          'Connect the website session: open this account, tap Edit, '
          'then "Website session", and sign in on the website (tick '
          '"Remember me"). If the check keeps failing, the action needs '
          'the mobile app for now.',
        );
      }
      stage = 'run-script';
      return await _runScriptFreshRetry(
        entry,
        script,
        timeout,
        freshWindow: !existed,
      );
    } on Object catch (error) {
      // §928: a failed leg logs its stage and class
      // at info, like a successful one — before,
      // only success logged and a ~385 ms death
      // (Haven, 2026-12-23) left no trace of where.
      _logger.info('Hidden web session leg', {
        'host': host,
        'ms': watch.elapsedMilliseconds,
        'outcome': hiddenSessionFailureOutcome(error),
        'stage': stage,
      });
      rethrow;
    }
  }

  /// Navigates the hidden window for [host] to [url] with a
  /// top-level navigation and runs [script] in the loaded page —
  /// the desktop twin of [PhilomenaWebExecutor.navigateAndRun].
  /// A top-level navigation is the only thing that completes a
  /// Cloudflare JavaScript challenge; a fetch from the previously
  /// loaded page cannot.
  static Future<String> navigateAndRun({
    required String host,
    required String url,
    required String script,
    String? readyScript,
    Duration timeout = const Duration(seconds: 30),
    bool waitForLoad = true,
    Map<String, String> seedCookies = const {},
    Map<String, String> seedWebStorage = const {},
    bool reuseStandingPage = false,
  }) => _queueFor(host).run(
    () => _navigateAndRun(
      host: host,
      url: url,
      script: script,
      readyScript: readyScript,
      timeout: timeout,
      waitForLoad: waitForLoad,
      seedCookies: seedCookies,
      seedWebStorage: seedWebStorage,
      reuseStandingPage: reuseStandingPage,
    ),
  );

  /// §1161: Linux hidden leg with a stored session runs
  /// in a headless WebKitGTK view seeded before first
  /// navigation — desktop_webview_window has no cookie
  /// API, so its window was born guest and every hidden
  /// like ran signed out (Okami 2026-12-29 13:54 CST).
  /// Bridge shim maps desktopWebview.postMessage onto
  /// the WebKit message handler; silence §902 applies;
  /// values never log, only seeded=true/false.
  static Future<String> _navigateAndRunHeadless({
    required String host,
    required String url,
    required String script,
    String? readyScript,
    required Duration timeout,
    required Map<String, String> seedCookies,
    Map<String, String> seedWebStorage = const {},
  }) async {
    final Stopwatch watch = Stopwatch()..start();
    // §1194 log amendment (Okami 2026-12-30 12:12 CST):
    // Tailspace hidden leg seeded=true died failed-other
    // in ~120 ms, SessionDetect ready — before any page
    // read, with no stage named. Track stage + accepted
    // seed count so the next log names the dying step.
    String stage = 'create';
    int seededCookies = 0;
    final wk.WebkitWebview view = await wk.WebkitWindow.create(
      configuration: const wk.WebkitConfiguration(
        title: 'FluffyHoofs website helper',
        headless: true,
        muted: true,
      ),
    );
    final Completer<String> pending = Completer<String>();
    view.addOnWebMessageReceivedCallback((String message) {
      if (!pending.isCompleted) pending.complete(message);
    });
    try {
      view.addScriptToExecuteOnDocumentCreated(
        'window.desktopWebview={postMessage:function(c,v){'
        'window.webkit.messageHandlers.msgToNative.postMessage(v);}};',
      );
      // §1181: storage-lived sessions (Sheezy) seed
      // before page scripts read localStorage.
      final String storageJs = hiddenSeedWebStorageJs(seedWebStorage);
      if (storageJs.isNotEmpty) {
        view.addScriptToExecuteOnDocumentCreated(storageJs);
      }
      stage = 'seed-cookies';
      // §1223 (Okami 2026-12-30 14:45 CST, PC: «No carga
      // furaffinity con sesión todavia»): a SoupCookie seeded
      // for the apex host is host-only — invisible after the
      // site redirects apex -> www, so the fresh headless jar
      // was born guest on www despite §1190 seeding. Seed the
      // www twin too: each host only ever receives its own
      // copy, so no duplicate pair rides one request (the
      // §1166 Inkbunny duplicate was www+apex in one jar read
      // by one host; host-only copies cannot collide).
      // §1411: nhentai capture seeds parent domain only
      // (§1394); hidden apex+www copies could compete
      // after a canonical redirect. One parent copy.
      final List<String> seedDomains = host == 'nhentai.net'
          ? const ['.nhentai.net']
          : [
              host,
              if (!host.startsWith('www.') && host.contains('.')) 'www.$host',
            ];
      wk.WebkitCookie seedCookie(MapEntry<String, String> e, String domain) =>
          wk.WebkitCookie(
            name: e.key,
            value: e.value,
            domain: domain,
            path: '/',
            expires: null,
            secure: true,
            httpOnly: false,
            sessionOnly: false,
          );
      try {
        await view.setCookies([
          for (final String domain in seedDomains)
            for (final MapEntry<String, String> e in seedCookies.entries)
              seedCookie(e, domain),
        ]);
        seededCookies = seedCookies.length;
      } on Object catch (_) {
        // §1194: one rejected analytics/tracker cookie in
        // the saved jar must not kill the whole leg
        // before launch — seed one by one, skipping the
        // rejected, so the session cookie still lands.
        for (final MapEntry<String, String> e in seedCookies.entries) {
          bool landed = false;
          for (final String domain in seedDomains) {
            try {
              await view.setCookies([seedCookie(e, domain)]);
              landed = true;
            } on Object catch (_) {}
          }
          if (landed) seededCookies++;
        }
      }
      stage = 'launch';
      view.launch(url);
      // Readiness: poll probe like _waitForCsrf.
      // §1191 log amendment (Okami 2026-12-30 11:52
      // CST log): Itaku hidden like seeded=true yet
      // burned the full 40 s twice, SessionDetect
      // ready. The CF-only probe answers YES on the
      // blank/loading document, so the script ran
      // before navigation committed and its fetch
      // context died with the redirect — post never
      // arrived. Require a committed document first,
      // like _waitForCsrf's waitForLoad=false guard.
      // §1310: committed https document on the host
      // first — blank pre-navigation YES killed the
      // script context (see hiddenHeadlessReadyProbe).
      final String probe = hiddenHeadlessReadyProbe(host, readyScript);
      stage = 'readiness';
      bool ready = false;
      for (var i = 0; i < 60 && !ready; i++) {
        try {
          final String? r = await view.evaluateJavaScript(probe);
          ready = r == 'YES' || r == '"YES"';
        } on Object catch (_) {}
        if (!ready) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
      }
      if (!ready) {
        throw UnsupportedError(
          'The website helper could not load the site — '
          'the bot check did not complete.',
        );
      }
      stage = 'run-script';
      try {
        await view.evaluateJavaScript('$hiddenWebSessionSilenceJs\n$script');
      } on Object catch (error) {
        // §1216: async script Promise result throws
        // Unsupported result type; bridge answer is
        // still coming — await it below.
        if (!isAsyncScriptResultError(error)) rethrow;
      }
      final String result = await pending.future.timeout(timeout);
      _logger.info('Hidden web session leg', {
        'host': host,
        'ms': watch.elapsedMilliseconds,
        'outcome': 'ok',
        'seeded': true,
        'seededCookies': seededCookies,
        'engine': 'webkit-headless',
      });
      return result;
    } on Object catch (error) {
      _logger.info('Hidden web session leg', {
        'host': host,
        'ms': watch.elapsedMilliseconds,
        'outcome': hiddenSessionFailureOutcome(error),
        'seeded': true,
        'seededCookies': seededCookies,
        'stage': stage,
        'detail': hiddenSessionJsErrorDetail(error),
        'engine': 'webkit-headless',
      });
      rethrow;
    } finally {
      view.close();
    }
  }

  static Future<String> _navigateAndRun({
    required String host,
    required String url,
    required String script,
    String? readyScript,
    Duration timeout = const Duration(seconds: 30),
    bool waitForLoad = true,
    Map<String, String> seedCookies = const {},
    Map<String, String> seedWebStorage = const {},
    bool reuseStandingPage = false,
  }) async {
    if (Platform.isLinux &&
        (seedCookies.isNotEmpty || seedWebStorage.isNotEmpty)) {
      return _navigateAndRunHeadless(
        host: hiddenSessionHostKey(host),
        url: url,
        script: script,
        readyScript: readyScript,
        timeout: timeout,
        seedCookies: seedCookies,
        seedWebStorage: seedWebStorage,
      );
    }
    if (seedCookies.isNotEmpty || seedWebStorage.isNotEmpty) {
      // Windows: desktop_webview_window has no cookie
      // API; log honestly, Dio leg carries the session.
      _logger.info('Hidden web session leg', {
        'host': hiddenSessionHostKey(host),
        'outcome': 'seed-unsupported',
        'seeded': false,
      });
    }
    if (!philomenaDesktopWebView) {
      throw UnsupportedError(
        'The desktop website helper only runs on Windows and Linux.',
      );
    }
    host = hiddenSessionHostKey(host);
    // §920: time the hidden-session leg (queue wait is
    // outside this — it starts when the leg runs) so an
    // exported log can tell app-side waiting from the
    // network: host + milliseconds only, never the URL.
    // §928: failure logs too, with the stage that died
    // and the failure class — Haven's leg died in
    // ~385 ms on Okami's PC (2026-12-23 log) and only
    // the caller's bare `failed` survived, because
    // this log line was success-only.
    final Stopwatch watch = Stopwatch()..start();
    final bool existed = _webviews.containsKey(host);
    String stage = 'ensure-window';
    try {
      final _DesktopWebview entry = await _ensureWebview(
        host,
        readyScript: readyScript,
        initialUrl: url,
        waitForLoad: waitForLoad,
      );
      if (entry.pending != null) {
        throw StateError('A website write is already running.');
      }
      if (!existed) {
        // §920: the window was just created on this very
        // page and _ensureWebview already waited for the
        // readiness probe there — navigating again would
        // reload the episode page for nothing.
        stage = 'readiness';
        if (!entry.ready) {
          throw UnsupportedError(
            'The website helper could not load the site — the bot check '
            'did not complete, so there is no page to run the action in. '
            'Connect the website session: open this account, tap Edit, '
            'then "Website session", and sign in on the website (tick '
            '"Remember me"). If the check keeps failing, the action needs '
            'the mobile app for now.',
          );
        }
        stage = 'run-script';
        final String result = await _runScriptFreshRetry(
          entry,
          script,
          timeout,
          freshWindow: true,
        );
        _logger.info('Hidden web session leg', {
          'host': host,
          'ms': watch.elapsedMilliseconds,
          'freshWindow': true,
          'outcome': 'ok',
        });
        return result;
      }
      // §1350: warm probe on the standing page —
      // no launch, no reload: the page state the
      // first probe earned (poster tapped, preroll
      // skipped/finished, handshake minted) is the
      // whole point of the second attempt. Only a
      // ready existing window qualifies; anything
      // else navigates normally below.
      if (reuseStandingPage && entry.ready) {
        stage = 'run-script';
        final String result = await _runScript(entry, script, timeout);
        _logger.info('Hidden web session leg', {
          'host': host,
          'ms': watch.elapsedMilliseconds,
          'freshWindow': false,
          'standing': true,
          'outcome': 'ok',
        });
        return result;
      }
      // The entry's readiness is for the home page it launched with:
      // navigating invalidates it, so it is re-waited below.
      entry.ready = false;
      stage = 'launch';
      // §1344: stamp the old document before launch
      // so wait-commit below can tell it apart from
      // the navigation's new document — URL equality
      // cannot, when the leg stands on the same page
      // it just launched (HentaiDB /comics enrich).
      final String navStamp = '${DateTime.now().microsecondsSinceEpoch}';
      try {
        await _evaluate(entry.webview, hiddenNavStampJs(navStamp));
      } on Object catch (_) {}
      await entry.webview.launch(url);
      stage = 'wait-commit';
      await _waitForCommit(entry.webview, navStamp);
      // §902: silence the standing page at once — TikTok
      // /foryou (and YouTube/Kick/Twitch homes) autoplay
      // with sound in this hidden window and it stays
      // alive idle after the fetch (ghost audio).
      unawaited(
        entry.webview
            .evaluateJavaScript(hiddenWebSessionSilenceJs)
            .then((_) {}, onError: (Object _) {}),
      );
      // Wait for the navigation to settle on the target URL: launch()
      // returns before the window reports loading, so the settled-state
      // check in _waitForCsrf would otherwise read the old page.
      // Best-effort and bounded: a redirect (e.g. to www.) changes
      // the URL, and then the readiness probe below is the real gate.
      stage = 'wait-url';
      await _waitForUrl(entry.webview, url);
      stage = 'readiness';
      entry.ready = await _waitForCsrf(
        entry.webview,
        readyScript: readyScript,
        waitForLoad: waitForLoad,
      );
      if (!entry.ready) {
        throw UnsupportedError(
          'The website helper could not load the site — the bot check '
          'did not complete, so there is no page to run the action in. '
          'Connect the website session: open this account, tap Edit, '
          'then "Website session", and sign in on the website (tick '
          '"Remember me"). If the check keeps failing, the action needs '
          'the mobile app for now.',
        );
      }
      stage = 'run-script';
      final String result = await _runScript(entry, script, timeout);
      _logger.info('Hidden web session leg', {
        'host': host,
        'ms': watch.elapsedMilliseconds,
        'freshWindow': false,
        'outcome': 'ok',
      });
      return result;
    } on Object catch (error) {
      _logger.info('Hidden web session leg', {
        'host': host,
        'ms': watch.elapsedMilliseconds,
        'freshWindow': !existed,
        'outcome': hiddenSessionFailureOutcome(error),
        'stage': stage,
      });
      rethrow;
    }
  }

  /// §1344: waits until the document stamped before
  /// launch is gone — the navigation committed a new
  /// document and the script context will survive.
  /// Bounded and never throws: a bfcache restore or a
  /// no-op launch keeps the stamp, and after the wait
  /// the readiness probe is still the real gate (the
  /// old document's fetch context is intact then).
  static Future<void> _waitForCommit(Webview webview, String stamp) async {
    final DateTime deadline = DateTime.now().add(const Duration(seconds: 5));
    while (DateTime.now().isBefore(deadline)) {
      try {
        final Object? result = await _evaluate(
          webview,
          hiddenNavProbeJs(stamp),
          timeout: const Duration(seconds: 2),
        );
        if (hiddenNavCommitted(result)) return;
      } on Object catch (_) {
        // Navigation in flight: the probe itself can
        // die with the old context; keep polling.
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  /// Waits until the window's navigation settled on [url] (or the
  /// wait expires): the URL comparison is lenient about a `www.`
  /// prefix and a trailing slash, which redirects change. Never
  /// throws — the readiness probe after it is the real gate.
  static Future<void> _waitForUrl(
    Webview webview,
    String url, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    String normalize(String value) {
      final Uri? uri = Uri.tryParse(value);
      if (uri == null) return value;
      String host = uri.host;
      if (host.startsWith('www.')) host = host.substring(4);
      String path = uri.path;
      if (path.length > 1 && path.endsWith('/')) {
        path = path.substring(0, path.length - 1);
      }
      return '$host$path';
    }

    final String wanted = normalize(url);
    final DateTime deadline = DateTime.now().add(timeout);
    bool sawLoading = false;
    while (DateTime.now().isBefore(deadline)) {
      try {
        final WebviewNavigationState state = webview.navigationState.value;
        if (state.isLoading) sawLoading = true;
        // §920: the navigation committing to the target
        // URL is enough — the readiness probe gates the
        // script, and it now answers while the page is
        // still loading. Waiting for isLoading to clear
        // here paid the full ad/tracker tail of every
        // episode page before the probe even ran. A
        // redirect settles on a different URL: once a
        // load was seen and finished, that page is the
        // answer too instead of burning the whole 5 s.
        if (state.url != null && normalize(state.url!) == wanted) {
          return;
        }
        if (sawLoading && !state.isLoading && state.url != null) {
          return;
        }
      } on Object catch (_) {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  /// Runs [script] in [entry]'s window and returns the string the
  /// script posts back through the [channelName] bridge.
  ///
  /// `evaluateJavaScript` throws for async scripts: the script
  /// returns a Promise, and the plugin cannot serialize that result
  /// (`PlatformException(javascript_error, Unsupported result type)`,
  /// verified in the dww-poc on Linux, 2026-12-02) — even though the
  /// script keeps running in the page and its answer still arrives
  /// through the bridge. So that specific error is swallowed here
  /// and the bridge answer below is awaited; any other error (the
  /// window closed, a bad script) is real and is rethrown.
  /// §930 (Okami 2026-12-23 10:15 CST log PC,
  /// §926+§928+§929): the first run-script on a
  /// fresh hidden window dies by ~30 s timeout —
  /// embed.settlar.io, anipm.pk, toonkotsu.com and
  /// tiktok.com all show it — while the next leg on
  /// the now-created window answers in ~200 ms.
  /// §928 only retried fast deaths, so AniPM's
  /// embed-session leg burned its only attempt on
  /// the fresh window and fell back outside. One
  /// retry after a fresh-window timeout, on the
  /// warm window; a reused-window timeout is real
  /// and propagates. Bounded: never a third run.
  static Future<String> _runScriptFreshRetry(
    _DesktopWebview entry,
    String script,
    Duration timeout, {
    required bool freshWindow,
  }) async {
    if (!freshWindow) return _runScript(entry, script, timeout);
    // §931 (Okami 2026-12-23 10:21 CST: «Tambien
    // anikoto», MegaPlay window): rerunning the
    // real script after a fresh-window timeout
    // cannot save a long probe — Anikoto's polls
    // ~24 s, so attempt + retry outlived the
    // caller's 45 s budget and died classified
    // before the warm attempt could answer.
    // Absorb the fresh-window bridge death with
    // a trivial ping instead (the §930 log shape:
    // first script on a fresh window never posts
    // back, the next answers in ~200 ms), then
    // run the real script once, warm. Ping
    // failures are ignored: by the real run the
    // window has had its warm-up either way.
    for (int attempt = 0; attempt < 2; attempt++) {
      entry.acceptWarm = true;
      try {
        await _runScript(
          entry,
          // §946: wait for the bridge injection
          // instead of throwing on it (fresh window).
          "(function(){var n=0;var t=setInterval(function(){"
          "if(window.desktopWebview){clearInterval(t);"
          "window.desktopWebview.postMessage('$channelName','warm');}"
          "else if(++n>60){clearInterval(t);}},50);})()",
          const Duration(seconds: 4),
        );
        break;
      } on TimeoutException {
        // Dead bridge on the fresh window; the
        // next script is the warm one (§930 log).
        continue;
      } on Object {
        break;
      } finally {
        entry.acceptWarm = false;
      }
    }
    return _runScript(entry, script, timeout);
  }

  static Future<String> _runScript(
    _DesktopWebview entry,
    String script,
    Duration timeout,
  ) async {
    final Completer<String> pending = Completer<String>();
    entry.pending = pending;
    try {
      try {
        // §902: re-assert silence inside the page the
        // script runs on (navigation replaced it).
        await _evaluate(entry.webview, '$hiddenWebSessionSilenceJs\n$script');
      } on PlatformException catch (e) {
        if (isAsyncScriptResultError(e)) {
          _logger.debug(
            'evaluateJavaScript threw for the async script result; '
            'waiting for the bridge answer instead',
          );
        } else if (e.code == 'javascript_error') {
          // §946: bridge not injected yet on a fresh
          // window (desktopWebview undefined, Okami
          // 2026-12-24 log) is warm-up noise, not a
          // probe death — the retry below runs once
          // the bridge lands; don't log it as an error.
          final bool bridgeMissing = (e.message ?? '').contains(
            'desktopWebview',
          );
          // §931: name the actual JS error (sanitized)
          // — failed-javascript alone could not tell
          // megaplay's ~1 s death apart.
          if (!bridgeMissing) {
            _logger.info('Hidden web session js error', {
              'detail': hiddenSessionJsErrorDetail(e),
            });
          }
          // §928: evaluating while the fresh window is
          // still committing its first navigation can
          // throw javascript_error at once (the ~385 ms
          // Haven death shape) even though the script
          // itself is valid — node --check passes every
          // probe. One retry after a beat, on the same
          // pending slot; a real syntax error throws
          // again and propagates classified.
          await Future<void>.delayed(const Duration(milliseconds: 500));
          try {
            await _evaluate(
              entry.webview,
              '$hiddenWebSessionSilenceJs\n$script',
            );
          } on PlatformException catch (retry) {
            if (!isAsyncScriptResultError(retry)) {
              rethrow;
            }
          } on TimeoutException {
            // §1350: evaluate hung, script may still
            // be running — bridge answer below.
          }
        } else {
          rethrow;
        }
      } on TimeoutException {
        // §1350: evaluate hung past its bound; the
        // script itself keeps running in the page
        // and its answer rides the bridge, awaited
        // with the caller's timeout below.
        _logger.debug(
          'evaluateJavaScript timed out; '
          'waiting for the bridge answer instead',
        );
      }
      return await pending.future.timeout(timeout);
    } finally {
      if (entry.pending == pending) entry.pending = null;
    }
  }

  /// Reads a Philomena tag page (`/tags/<slug>`) from inside the
  /// hidden window and extracts the tag's associated links and
  /// users — the same page the mobile executor reads, because the
  /// JSON API deliberately omits artist-link URLs.
  static Future<
    ({
      List<({String text, String href})> links,
      List<({String text, String href})> users,
    })
  >
  readTagPage({
    required String host,
    required String slug,
    Map<String, String> seedCookies = const {},
  }) async {
    final String script =
        '''
      (async () => {
        const post = (value) => window.desktopWebview?.postMessage('$channelName', value);
        const sectionAnchors = (doc, label, stopLabels, filter) => {
          const out = [];
          const walker = doc.createTreeWalker(doc.body, NodeFilter.SHOW_TEXT | NodeFilter.SHOW_ELEMENT);
          let node, found = false;
          while ((node = walker.nextNode())) {
            if (!found) {
              if (node.nodeType === 3 && node.textContent.trim() === label) found = true;
              continue;
            }
            if (node.nodeType === 3) {
              const t = node.textContent.trim();
              if (stopLabels.some((s) => t.startsWith(s))) break;
              continue;
            }
            if (node.tagName === 'A') {
              const raw = node.getAttribute('href') || '';
              if (!filter(raw)) break;
              const href = raw.startsWith('/') ? location.origin + raw : raw;
              out.push({text: (node.textContent || '').trim(), href});
            }
          }
          return out;
        };
        try {
          const res = await fetch('/tags/$slug');
          if (!res.ok) { post('error:status:' + res.status); return; }
          const html = await res.text();
          const doc = new DOMParser().parseFromString(html, 'text/html');
          const links = sectionAnchors(doc, 'Associated links:', ['Associated users:'], (href) => /^https?:\\/\\//.test(href) && !href.includes(location.host));
          const users = sectionAnchors(doc, 'Associated users:', [], (href) => href.includes('/profiles/'));
          post(JSON.stringify({links, users}));
        } catch (e) {
          post('error:' + e);
        }
      })();
    ''';
    String result;
    try {
      result = seedCookies.isNotEmpty && Platform.isLinux
          ? await navigateAndRun(
              host: host,
              url: normalizeHostUrl(host),
              script: script,
              seedCookies: seedCookies,
            )
          : await run(host: host, script: script);
    } on TimeoutException {
      throw UnsupportedError(
        'The site took too long to answer. '
        'Check the connection and try again.',
      );
    }
    _logger.debug('Website tag page answered', {'result': result});
    if (result.startsWith('error:')) {
      throw UnsupportedError(
        'Website tag page failed '
        '(${result.substring('error:'.length)}).',
      );
    }
    final Map<String, dynamic> data =
        jsonDecode(result) as Map<String, dynamic>;
    List<({String text, String href})> parse(String key) =>
        ((data[key] as List? ?? []).whereType<Map>())
            .map(
              (e) => (
                text: e['text'] as String? ?? '',
                href: e['href'] as String? ?? '',
              ),
            )
            .where((e) => e.href.isNotEmpty)
            .toList();
    return (links: parse('links'), users: parse('users'));
  }

  /// Performs one Philomena website write (`fave` or `vote` on the
  /// HTML endpoint) from inside the hidden window, exactly the way
  /// the site's own JavaScript does it: the CSRF token is read from
  /// the page's own meta tag and the request is a `fetch` with
  /// `x-csrf-token` and `x-requested-with: xmlhttprequest`.
  /// Redirects are not followed: a redirect means the session
  /// expired and the site is sending us to the login page.
  static Future<void> write({
    required String host,
    required String path,
    required String method,
    Map<String, dynamic>? body,
    Map<String, String> seedCookies = const {},
    Map<String, String> seedWebStorage = const {},
  }) async {
    final String script = philomenaWriteScript(
      path: path,
      method: method,
      body: body,
      channelName: channelName,
    );
    Future<String> runOnce(Map<String, String> seed) =>
        (seed.isNotEmpty || seedWebStorage.isNotEmpty) && Platform.isLinux
        ? navigateAndRun(
            host: host,
            url: normalizeHostUrl(host),
            script: script,
            seedCookies: seed,
            seedWebStorage: seedWebStorage,
          )
        : run(host: host, script: script);
    String result;
    try {
      // §1216 first pass drops a stale anonymous
      // `_philomena_key` beside remember-me; §1224
      // retries the full seed when that pass answers
      // guest/expired (remember-me dead, session alive).
      // §1230: a thrown first pass retries too.
      final Map<String, String> droppedSeed = philomenaWriteSeedCookies(
        seedCookies,
      );
      bool retriedFullSeed = false;
      try {
        result = await runOnce(droppedSeed);
      } on Object catch (e) {
        if (!philomenaWriteRetryFullSeedOnThrow(seedCookies, droppedSeed)) {
          rethrow;
        }
        _logger.info('PhilomenaWrite leg=hidden-retry-full-seed', {
          'host': hiddenSessionHostKey(host),
          'first': 'thrown:${e.runtimeType}',
        });
        retriedFullSeed = true;
        result = await runOnce(seedCookies);
      }
      if (!retriedFullSeed &&
          philomenaWriteRetryFullSeed(result, seedCookies)) {
        _logger.info('PhilomenaWrite leg=hidden-retry-full-seed', {
          'host': hiddenSessionHostKey(host),
          'first': result,
        });
        result = await runOnce(seedCookies);
      }
      // §1267: 401/403/419 with stale clearance cookies
      // seeded beside the session — retry navigating
      // session-only so clearance re-mints fresh.
      if (philomenaWriteRetrySessionOnly(result, seedCookies)) {
        _logger.info('PhilomenaWrite leg=hidden-retry-session-only', {
          'host': hiddenSessionHostKey(host),
          'first': result,
        });
        result = await runOnce(philomenaWriteSessionOnlySeed(seedCookies));
      }
    } on TimeoutException {
      throw UnsupportedError(
        'The site took too long to answer the like. '
        'Check the connection and try again.',
      );
    }
    _logger.debug('Website write answered', {'result': result});
    if (result == 'no-csrf' || result == 'redirected' || result == 'guest') {
      throw UnsupportedError(
        'Your website session has expired. '
        'Connect the website session: open this account, tap Edit, '
        'then "Website session", and sign in on the website '
        '(tick "Remember me").',
      );
    }
    if (result.startsWith('status:')) {
      final int status = int.parse(result.substring('status:'.length));
      if (status >= 200 && status < 300) return;
      throw UnsupportedError('The site answered the like with status $status.');
    }
    throw UnsupportedError('Website write failed ($result).');
  }
}

/// One hidden browser window for one Philomena host, with the
/// write-in-flight state the mobile executor keeps in statics.
class _DesktopWebview {
  _DesktopWebview(this.webview);

  final Webview webview;
  Completer<String>? pending;
  bool ready = false;

  /// §931: a late warm-up ping answer must never
  /// complete the real script's pending slot.
  bool acceptWarm = false;

  void deliverResult(String message) {
    if (message == 'warm' && !acceptWarm) return;
    pending?.complete(message);
    pending = null;
  }

  void failPending(Object error) {
    pending?.completeError(error);
    pending = null;
  }
}
