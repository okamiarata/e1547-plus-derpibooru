import 'dart:async';
import 'dart:convert';

import 'package:e1547/logs/logs.dart';
import 'package:webview_flutter/webview_flutter.dart';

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
/// whenever the active identity is a Philomena host. It registers
/// itself here; the data layer (`PostClient`) reaches it through
/// this static registry because a WebView can only live in the
/// widget tree, while the client is built by the factory below it.
class PhilomenaWebExecutor {
  static WebViewController? _controller;
  static Completer<String>? _pending;
  static Completer<void>? _readyWaiter;
  static bool _ready = false;

  static final Logger _logger = Logger('PhilomenaWeb');

  /// The name of the JavaScript channel the hidden WebView uses to
  /// post write results back. The widget registers a channel with
  /// this name; the scripts [write] runs post to it.
  static const String channelName = 'PhilomenaWebResult';

  /// Whether the hidden WebView is mounted.
  static bool get isAttached => _controller != null;

  /// Called by the hidden WebView widget when it mounts.
  static void attach(WebViewController controller) {
    _controller = controller;
    _ready = false;
    _readyWaiter = Completer<void>();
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
    _readyWaiter = Completer<void>();
  }

  /// Called by the hidden WebView widget when its page finished
  /// loading.
  static void markReady() {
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

  static Future<void> _waitReady() async {
    if (_ready) return;
    final Completer<void>? waiter = _readyWaiter;
    if (waiter == null) {
      throw UnsupportedError(
        'The Derpibooru website helper is not ready yet. '
        'Wait a moment and try the like again.',
      );
    }
    await waiter.future.timeout(const Duration(seconds: 15));
  }

  /// Runs [script] in the hidden WebView and returns the string the
  /// script posts back through the [channelName] channel.
  static Future<String> run(
    String script, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final WebViewController? controller = _controller;
    if (controller == null) {
      throw UnsupportedError(
        'The Derpibooru website helper is not running. '
        'Restart the app and try the like again.',
      );
    }
    if (_pending != null) {
      throw StateError('A Derpibooru website write is already running.');
    }
    await _waitReady();
    final Completer<String> pending = Completer<String>();
    _pending = pending;
    try {
      await controller.runJavaScript(script);
      return await pending.future.timeout(timeout);
    } finally {
      if (_pending == pending) _pending = null;
    }
  }

  /// Performs one Philomena website write (`fave` or `vote` on the
  /// HTML endpoint) from inside the hidden WebView, exactly the way
  /// the site's own JavaScript does it (`assets/js/utils/requests.ts`):
  /// the CSRF token is read from the page's own meta tag and the
  /// request is a `fetch` with `x-csrf-token` and
  /// `x-requested-with: xmlhttprequest`. Redirects are not followed:
  /// a redirect means the session expired and the site is sending us
  /// to the login page.
  static Future<void> write({
    required String path,
    required String method,
    Map<String, dynamic>? body,
  }) async {
    final String script =
        '''
      (async () => {
        const post = (value) => $channelName.postMessage(value);
        const token = document.querySelector('meta[name="csrf-token"]')?.content;
        if (!token) { post('no-csrf'); return; }
        try {
          const res = await fetch('$path', {
            method: '$method',
            redirect: 'manual',
            headers: {
              'x-csrf-token': token,
              'x-requested-with': 'xmlhttprequest',
              'content-type': 'application/json',
            },
            body: ${body == null ? 'undefined' : jsonEncode(body)},
          });
          if (res.type === 'opaqueredirect' || res.status === 0) {
            post('redirected');
          } else {
            post('status:' + res.status);
          }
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
        'Derpibooru took too long to answer the like. '
        'Check the connection and try again.',
      );
    }
    _logger.debug('Website write answered', {'result': result});
    if (result == 'no-csrf') {
      throw UnsupportedError(
        'Your Derpibooru website session has expired. '
        'Connect the website session: open this account, tap Edit, '
        'then "Website session", and sign in on the website '
        '(tick "Remember me").',
      );
    }
    if (result == 'redirected') {
      throw UnsupportedError(
        'Your Derpibooru website session has expired. '
        'Connect the website session: open this account, tap Edit, '
        'then "Website session", and sign in on the website '
        '(tick "Remember me").',
      );
    }
    if (result.startsWith('status:')) {
      final int status = int.parse(result.substring('status:'.length));
      if (status >= 200 && status < 300) return;
      throw UnsupportedError(
        'Derpibooru answered the like with status $status.',
      );
    }
    throw UnsupportedError('Derpibooru website write failed ($result).');
  }
}
