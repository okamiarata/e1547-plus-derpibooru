import 'dart:async';
import 'dart:convert';
import 'dart:io' show Cookie;

import 'package:e1547/logs/logs.dart';
import 'package:e1547/shared/shared.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_cookie_manager_plus/webview_cookie_manager_plus.dart';

/// Runs Philomena website writes (fave/vote) inside the app's hidden
/// WebView instead of Dio.
///
/// Dio cannot pass Anubis: it is a plain HTTP client, and Anubis is
/// built to tell real browsers from HTTP clients. Both adapters were
/// tried and each failed a different way — Cronet regenerates the
/// Cookie header from its own store (which only ever learned the
/// anonymous `_philomena_key` mints the JSON API hands out, so the
/// captured session never reached the server), and dart:io sends the
/// right cookies but its TLS fingerprint is not a browser's, so
/// Anubis answers the deny page even with a valid session and a
/// current browser user agent. The hidden WebView is a real browser
/// (same engine, cookies and user agent as the capture WebView,
/// which passes Anubis), so the site's own JavaScript `fetch` just
/// works there.
///
/// The hidden WebView is mounted at the app root by
/// `PhilomenaWebViewHost` (see `lib/post/widget/philomena_webview.dart`)
/// whenever the active identity is a Philomena host — on mobile only:
/// `webview_flutter` has no Windows or Linux implementation (see
/// [philomenaWebViewSupported]). Desktop runs the same writes in a
/// separate native browser window instead (see
/// `PhilomenaDesktopWebExecutor`); [run] below refuses desktop
/// outright so a mobile-only call site can never hang on a helper
/// that does not exist there. It registers itself here; the data
/// layer (`PostClient`) reaches it through this static registry
/// because a WebView can only live in the widget tree, while the
/// client is built by the factory below it.
/// §1410 (Okami 2027-01-01 16:45 CST, Android
/// build §1395–§1406: «Aun no carga
/// myhentaigallery», skeleton; PC same build
/// loads Home ok hidden attempts=2 seeded=3):
/// desktop replicates readiness by polling a
/// not-challenge probe before running the
/// script (§915/§1191), mobile only waited
/// onPageFinished — which fires for the
/// Cloudflare interstitial itself, so the
/// script started on the challenge page and
/// its context died when the solved page
/// reloaded, post never arriving. Same probe
/// shape as desktop (JSD script stripped,
/// committed https document required).
const String mobileHiddenReadyProbeJs =
    "(function(){if(location.protocol!=='https:'"
    "||!document.documentElement"
    "||document.readyState==='loading')return 'NO';"
    "var h=document.documentElement.innerHTML"
    ".toLowerCase().split('challenge-platform/scripts/jsd')"
    ".join('');return (h.indexOf('challenge-platform')!==-1"
    "||h.indexOf('cf-challenge')!==-1"
    "||h.indexOf('_cf_chl')!==-1"
    "||document.title.toLowerCase()"
    ".indexOf('just a moment')!==-1)?'NO':'YES';})()";

/// §1436: stamped probe — the §1344 desktop
/// nav-stamp twin. Probing from navigation
/// start would answer YES on the OLD standing
/// document (same host, complete, no challenge)
/// and the committing navigation would destroy
/// the script context before post(). The old
/// document is stamped before loadRequest/
/// reload; readiness requires the stamp gone
/// (a new document committed) on the target
/// host or its www twin (§1310 shape).
String mobileHiddenStampJs(String token) =>
    "window.__fluffyNavStamp = '$token'; 'stamped'";

String mobileHiddenReadyProbeFor(String host, String token) {
  final String bare = host.startsWith('www.') ? host.substring(4) : host;
  return "window.__fluffyNavStamp === '$token' || "
      "!(location.hostname === '$bare' || "
      "location.hostname === 'www.$bare' || "
      "location.hostname.endsWith('.$bare')) "
      "? 'NO' : $mobileHiddenReadyProbeJs";
}

/// §1436 (Okami 2027-01-02 01:26 CST, Android
/// build §1407–§1432 log: MyHentaiGallery Home
/// hidden ok posts=23 readiness-probed 863 ms,
/// then gpage/2 Dio 403, like Dio 403 + hidden
/// failed-timeout, Favorites hidden
/// failed-timeout, listing leg=hidden unusable
/// kind=failed-timeout ms=70004, detail Dio
/// 403): §1410's probe sat BEHIND a full-budget
/// onPageFinished wait. Home's load tail
/// finished, so the probe answered in 863 ms;
/// the account/detail navigations' load tail
/// (ads/trackers) never finished, so waitReady
/// burned the whole 50/55 s leg and neither
/// probe nor script ever ran — then the queued
/// listing leg hit its caller bound (55+15 s =
/// the logged 70004 ms) while still queued/
/// running on the one serial queue, poisoning
/// the legs behind it (class §1306/§1354).
/// Desktop never had this shape: §920 probes
/// while loading, §1356 caps load+probe so the
/// script always starts inside its budget.
/// Mobile twin now: probe from navigation
/// start (readyState guard above keeps a blank
/// committed document from answering YES),
/// reserving script time inside the same total
/// budget — the MyGallery scripts poll/abort
/// at 12–22 s, so the reserve covers their own
/// answer instead of the pending timeout
/// killing them mid-poll.
Duration mobileHiddenScriptReserve(Duration timeout) {
  final Duration half = timeout ~/ 2;
  return half < const Duration(seconds: 25)
      ? half
      : const Duration(seconds: 25);
}

/// §1436: a leg still queued this long past its
/// own budget has already been abandoned by
/// every bounded caller (MyGallery waits
/// runner+15 s from enqueue); running it anyway
/// only poisons the serial queue for another
/// full budget. Skip it at dequeue, honestly.
const Duration mobileHiddenQueueSlack = Duration(seconds: 15);

bool mobileHiddenQueueExpired(Duration waited, Duration timeout) =>
    waited > timeout + mobileHiddenQueueSlack;

class PhilomenaWebExecutor {
  // One hidden engine, one page at a time: concurrent operations
  // queue in order instead of failing. Rejecting the second one
  // surfaced the original challenge error on every section that
  // raced the first fallback (Resolve, Favorites, Profile each
  // asked for sign-in again).
  static final SequentialQueue _queue = SequentialQueue();

  static WebViewController? _controller;
  static Completer<String>? _pending;
  static Completer<void>? _readyWaiter;
  static bool _ready = false;
  static int _navStamp = 0;

  // §1335: mobile twin of the desktop rename — generic hidden
  // web session, so the logger names FluffyHoofs, not Philomena.
  static final Logger _logger = Logger('FluffyHoofsWeb');

  /// The name of the JavaScript channel the hidden WebView uses to
  /// post write results back. The widget registers a channel with
  /// this name; the scripts [write] runs post to it.
  static const String channelName = 'PhilomenaWebResult';

  /// Whether the hidden WebView is mounted.
  static bool get isAttached => _controller != null;

  /// §958 (Okami 2026-12-24 10:41 CST, Android log):
  /// «Bad state: Hidden Philomena WebView was removed»
  /// uncaught while stuck in Streaming. attach() arms
  /// a ready waiter nobody may ever await; detach()
  /// erroring it then surfaces as an uncaught framework
  /// error. ignore() marks that copy handled — a real
  /// awaiter in _waitReady still receives the error.
  /// §1367 (Okami, 2027-01-01 10:22 CST, Android):
  /// Bad state Hidden Philomena WebView was removed,
  /// uncaught at sync teardown — detach() errored a
  /// pending completer whose caller had already timed
  /// out / been cancelled, so nobody listened. Same
  /// §958 shape as the ready waiter: ignore() marks
  /// that copy handled, a real awaiter still gets it.
  static Completer<String> _newPending() {
    // §1373: this called itself — every hidden leg would
    // stack-overflow instead of running.
    final Completer<String> pending = Completer<String>();
    pending.future.ignore();
    return pending;
  }

  static Completer<void> _newReadyWaiter() {
    final Completer<void> waiter = Completer<void>();
    waiter.future.ignore();
    return waiter;
  }

  /// Called by the hidden WebView widget when it mounts.
  static void attach(WebViewController controller) {
    _controller = controller;
    _ready = false;
    _readyWaiter = _newReadyWaiter();
    _logger.debug('Hidden WebView attached');
  }

  /// Called by the hidden WebView widget when it unmounts.
  static void detach(WebViewController controller) {
    if (_controller == controller) {
      _controller = null;
      _ready = false;
      _pending?.completeError(
        StateError('Hidden Philomena WebView was removed.'),
      );
      _pending = null;
      _readyWaiter?.completeError(
        StateError('Hidden Philomena WebView was removed.'),
      );
      _readyWaiter = null;
    }
  }

  /// Called by the hidden WebView widget before it loads (or reloads)
  /// a page, so writes wait for the fresh page.
  static void markLoading() {
    _ready = false;
    // Reuse a waiter armed by navigateAndRun() before the navigation
    // started: replacing it would strand that waiter on a completer
    // nobody completes (a navigation that began while a write was
    // waiting then hung until the ready timeout instead of resuming
    // on the fresh page).
    final Completer<void>? waiter = _readyWaiter;
    if (waiter == null || waiter.isCompleted) {
      _readyWaiter = _newReadyWaiter();
    }
  }

  /// Called by the hidden WebView widget when its page finished
  /// loading.
  static void markReady() {
    // §902: hidden session never sounds — the standing
    // page (TikTok /foryou, YouTube/Kick homes)
    // autoplays with sound offstage otherwise.
    final WebViewController? controller = _controller;
    if (controller != null) {
      unawaited(
        controller
            .runJavaScript(hiddenWebSessionSilenceJs)
            .catchError((Object _) {}),
      );
    }
    _ready = true;
    _readyWaiter?.complete();
    _readyWaiter = null;
  }

  /// Called by the hidden WebView's JavaScript channel with the
  /// result of a write script.
  static void deliverResult(String message) {
    _pending?.complete(message);
    _pending = null;
  }

  static Future<void> _waitReady({
    Duration timeout = const Duration(seconds: 15),
  }) async {
    if (_ready) return;
    final Completer<void>? waiter = _readyWaiter;
    if (waiter == null) {
      throw UnsupportedError(
        'The website helper is not ready yet. '
        'Wait a moment and try the like again.',
      );
    }
    await waiter.future.timeout(timeout);
  }

  /// Navigates the hidden WebView to [url] with a top-level
  /// navigation and runs [script] in the loaded page, returning the
  /// string the script posts back through the [channelName] channel.
  ///
  /// A top-level navigation is the only thing that completes a
  /// Cloudflare JavaScript challenge: a `fetch` from the previously
  /// loaded page is intercepted by the challenge instead, so a read
  /// Dio cannot make because the clearance is stale must navigate
  /// first, then read. The navigation also refreshes the hidden
  /// WebView's clearance, and the widget's `onPageFinished` sync
  /// applies it to the live Dio (see `PhilomenaWebView`).
  ///
  /// The navigation waits longer than a plain write: the challenge
  /// itself takes a few seconds in a real browser.
  static Future<String> navigateAndRun(
    String url,
    String script, {
    Duration timeout = const Duration(seconds: 30),
    Map<String, String> seedCookies = const {},
    Map<String, String> seedWebStorage = const {},
    bool reuseStandingPage = false,
  }) {
    // §1436: stamp enqueue so a leg abandoned in
    // the serial queue is skipped at dequeue
    // (mobileHiddenQueueExpired) instead of
    // poisoning the legs behind it.
    final DateTime enqueued = DateTime.now();
    return _queue.run(() {
      final Duration waited = DateTime.now().difference(enqueued);
      if (mobileHiddenQueueExpired(waited, timeout)) {
        _logger.info('Hidden web session leg', {
          'host': Uri.tryParse(url)?.host ?? '',
          'outcome': 'queue-expired',
          'ms': waited.inMilliseconds,
          'engine': 'webview-mobile',
        });
        throw TimeoutException(
          'Hidden web session leg expired in queue.',
          timeout,
        );
      }
      return _navigateAndRun(
        url,
        script,
        timeout: timeout,
        seedCookies: seedCookies,
        seedWebStorage: seedWebStorage,
        reuseStandingPage: reuseStandingPage,
      );
    });
  }

  static Future<String> _navigateAndRun(
    String url,
    String script, {
    Duration timeout = const Duration(seconds: 30),
    Map<String, String> seedCookies = const {},
    Map<String, String> seedWebStorage = const {},
    bool reuseStandingPage = false,
  }) async {
    if (!philomenaWebViewSupported || philomenaDesktopWebView) {
      throw UnsupportedError(
        'The mobile website helper does not run on desktop; the '
        'desktop helper (a native browser window) is used there '
        'instead.',
      );
    }
    final WebViewController? controller = _controller;
    if (controller == null) {
      throw UnsupportedError(
        'The website helper is not running. '
        'Restart the app and try the like again.',
      );
    }
    if (_pending != null) {
      throw StateError('A website write is already running.');
    }
    // §1350: warm probe — already standing on this
    // page, run without reloading it (poster/
    // preroll/handshake state kept). A different
    // standing page navigates normally below.
    if (reuseStandingPage && seedCookies.isEmpty && seedWebStorage.isEmpty) {
      String? current;
      try {
        current = await controller.currentUrl();
      } on Object catch (_) {}
      final Uri? standing = Uri.tryParse(current ?? '');
      final Uri? wanted = Uri.tryParse(url);
      if (standing != null &&
          wanted != null &&
          standing.host == wanted.host &&
          standing.path == wanted.path) {
        final Completer<String> pending = _newPending();
        _pending = pending;
        try {
          await controller.runJavaScript('$hiddenWebSessionSilenceJs\n$script');
          return await pending.future.timeout(timeout);
        } finally {
          if (_pending == pending) _pending = null;
        }
      }
    }
    // Arm the ready waiter BEFORE navigating: markLoading() (from
    // onPageStarted) reuses it, and without it the pre-navigation
    // ready state would satisfy the wait immediately with the old
    // page.
    _ready = false;
    _readyWaiter = _newReadyWaiter();
    // §1161: seed stored session before navigating.
    if (seedCookies.isNotEmpty) {
      final String host = Uri.tryParse(url)?.host ?? '';
      try {
        // §1164: expire the domain-variant twin
        // (.host) of every seeded name first — a
        // stale duplicate from capture shadowed the
        // seeded host cookie and the server read the
        // dead session (nhentai like, §1098 pair).
        await WebviewCookieManager().setCookies([
          for (final String name in seedCookies.keys)
            Cookie(name, '')
              ..domain = '.$host'
              ..path = '/'
              ..expires = DateTime.fromMillisecondsSinceEpoch(0),
          for (final MapEntry<String, String> e in seedCookies.entries)
            Cookie(e.key, e.value)
              ..domain = host
              ..path = '/',
        ]);
      } on Object catch (_) {}
    }
    final Completer<String> pending = _newPending();
    _pending = pending;
    // §1354 (Okami 2027-01-01 02:36 CST, Android
    // build §1344–§1351, MyHentaiGallery Favorites
    // failed-timeout seeded=3): the mobile executor
    // applied [timeout] to EACH phase — waitReady
    // got the full budget, then the script pending
    // got it again — so a leg could occupy the
    // serial queue for twice the bound its caller
    // named (class §1306: caller abandons attempt 0
    // in the queue, attempt 1 dies behind it), and
    // a navigation whose onPageFinished never fired
    // burned the whole budget before the script's
    // own poll even started. [timeout] is now the
    // total budget across readiness, storage reload
    // and script answer, as every caller already
    // assumed; desktop navigateAndRun already
    // bounded the whole leg this way.
    final DateTime deadline = DateTime.now().add(timeout);
    Duration remaining() {
      final Duration left = deadline.difference(DateTime.now());
      if (left <= Duration.zero) {
        throw TimeoutException('Hidden web session leg timed out.', timeout);
      }
      return left;
    }

    // §1436: stamp the standing document so the
    // probe cannot pass on it (see
    // mobileHiddenReadyProbeFor).
    final String navToken =
        '${DateTime.now().microsecondsSinceEpoch}-${_navStamp++}';
    try {
      await controller
          .runJavaScriptReturningResult(mobileHiddenStampJs(navToken))
          .timeout(const Duration(seconds: 3));
    } on Object catch (_) {}
    try {
      await controller.loadRequest(Uri.parse(url));
      // §1181: storage-lived sessions (Sheezy) — seed
      // local/session storage, then reload so page
      // scripts boot signed-in. §1436: the seed
      // needs a committed document, not the load
      // tail — capped wait, swallowed, the probe
      // below still gates the script.
      final String storageJs = hiddenSeedWebStorageJs(seedWebStorage);
      if (storageJs.isNotEmpty) {
        try {
          await _waitReady(
            timeout: remaining() < const Duration(seconds: 10)
                ? remaining()
                : const Duration(seconds: 10),
          );
        } on Object catch (_) {}
        _ready = false;
        _readyWaiter = _newReadyWaiter();
        await controller.runJavaScript(storageJs);
        try {
          await controller
              .runJavaScriptReturningResult(mobileHiddenStampJs(navToken))
              .timeout(const Duration(seconds: 3));
        } on Object catch (_) {}
        await controller.reload();
      }
      // §1410/§1436: poll the not-challenge probe
      // from navigation start (desktop §920 shape),
      // never behind a full-budget onPageFinished
      // wait — a load tail that never finishes
      // must not burn the leg before probe/script.
      // Each evaluate is bounded so a busy page
      // cannot hang the poll; the solved page
      // reloading reads readyState=loading = NO.
      final Duration reserve = mobileHiddenScriptReserve(timeout);
      final Stopwatch probeWatch = Stopwatch()..start();
      bool probeReady = false;
      while (probeWatch.elapsed < const Duration(seconds: 30) &&
          remaining() > reserve) {
        Object? answer;
        try {
          answer = await controller
              .runJavaScriptReturningResult(
                mobileHiddenReadyProbeFor(
                  Uri.tryParse(url)?.host ?? '',
                  navToken,
                ),
              )
              .timeout(const Duration(seconds: 3));
        } on Object catch (_) {}
        if ('$answer'.replaceAll('"', '') == 'YES') {
          probeReady = true;
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      _logger.info('Hidden web session leg', {
        'host': Uri.tryParse(url)?.host ?? '',
        'outcome': 'readiness-probed',
        'ready': probeReady,
        'ms': probeWatch.elapsedMilliseconds,
        'engine': 'webview-mobile',
      });
      await controller.runJavaScript('$hiddenWebSessionSilenceJs\n$script');
      return await pending.future.timeout(remaining());
    } finally {
      if (_pending == pending) _pending = null;
    }
  }

  /// Runs [script] in the hidden WebView and returns the string the
  /// script posts back through the [channelName] channel.
  static Future<String> run(
    String script, {
    Duration timeout = const Duration(seconds: 30),
  }) => _queue.run(() => _run(script, timeout: timeout));

  static Future<String> _run(
    String script, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    if (!philomenaWebViewSupported || philomenaDesktopWebView) {
      throw UnsupportedError(
        'The mobile website helper does not run on desktop; the '
        'desktop helper (a native browser window) is used there '
        'instead.',
      );
    }
    final WebViewController? controller = _controller;
    if (controller == null) {
      throw UnsupportedError(
        'The website helper is not running. '
        'Restart the app and try the like again.',
      );
    }
    if (_pending != null) {
      throw StateError('A website write is already running.');
    }
    await _waitReady();
    final Completer<String> pending = _newPending();
    _pending = pending;
    try {
      await controller.runJavaScript('$hiddenWebSessionSilenceJs\n$script');
      return await pending.future.timeout(timeout);
    } finally {
      if (_pending == pending) _pending = null;
    }
  }

  /// Reads a Philomena tag page (`/tags/<slug>`) from inside the
  /// hidden WebView and extracts the tag's associated links and
  /// users.
  ///
  /// The JSON API deliberately omits artist-link URLs (the
  /// `ArtistLinkView` renders no `uri`), so the links the website
  /// shows under "Associated links" exist only in the tag page
  /// HTML — and Dio cannot fetch HTML pages (Anubis). The hidden
  /// WebView is a real browser, so its `fetch` gets the page and
  /// the extraction runs in the page itself; only the small result
  /// crosses the JS channel.
  ///
  /// The page renders the sections as plain text labels followed by
  /// plain anchors ("Associated links:" then the external links,
  /// "Associated users:" then `/profiles/...` links), so the
  /// extractor walks the page in document order from each label and
  /// collects the anchors until the next label — or the first anchor
  /// that does not match the section — appears.
  static Future<
    ({
      List<({String text, String href})> links,
      List<({String text, String href})> users,
    })
  >
  readTagPage({required String slug}) async {
    final String script =
        '''
      (async () => {
        const post = (value) => $channelName.postMessage(value);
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
      result = await run(script);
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
  /// HTML endpoint) from inside the hidden WebView, exactly the way
  /// the site's own JavaScript does it.
  ///
  /// §1266 (Okami 2026-12-31 00:29 CST, Derpibooru Android build
  /// §1251–§1265: «Derpibooru da error en android ahora al dar
  /// likw», toast session expired): the mobile leg was the only
  /// Philomena write never seeded — desktop got the full-seed
  /// two-pass leg in §1224/§1230, mobile ran the old script on
  /// whatever page/cookies the standing hidden WebView happened
  /// to hold, so a stale anonymous jar answered guest/redirect
  /// and the toast blamed an expired session. Same leg as
  /// desktop now: navigate seeded with the saved session
  /// (domain twin expired in [_navigateAndRun]), dropped-seed
  /// first pass (§1216), full-seed retry on guest/throw
  /// (§1224/§1230), shared script waiting for a signed-in
  /// marker. Sisters Furbooru/Tantabus/Ponybooru same executor.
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
      postBody: '$channelName.postMessage(value)',
    );
    final String url = host.startsWith('http') ? host : 'https://$host/';
    Future<String> runOnce(Map<String, String> seed) =>
        seed.isNotEmpty || seedWebStorage.isNotEmpty
        ? navigateAndRun(
            url,
            script,
            seedCookies: seed,
            seedWebStorage: seedWebStorage,
          )
        : run(script);
    String result;
    try {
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
