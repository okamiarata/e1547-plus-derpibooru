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
/// `readyScript` instead of its usual CSRF wait). The script just
/// fetches the link in the real browser, whose cookies and
/// Cloudflare clearance are live, and posts the status back.
///
/// Mobile runs in the hidden embedded WebView mounted by
/// `PhilomenaWebViewHost` (which also mounts for FurAffinity
/// hosts); desktop runs in a hidden native browser window
/// ([PhilomenaDesktopWebExecutor]).

import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/data/philomena_desktop.dart';
import 'package:e1547/post/data/philomena_web.dart';
import 'package:e1547/shared/shared.dart';

abstract final class FurAffinityWebExecutor {
  static final Logger _logger = Logger('FurAffinityWeb');

  /// Readiness probe for the desktop hidden window: the page is
  /// usable when it is not a Cloudflare challenge page. The
  /// challenge title is localized (`Just a moment...` in English,
  /// `Un instant…` in French), so the probe looks for the
  /// `challenge-platform` marker in the page instead.
  static const String desktopReadyScript =
      "document.documentElement.innerHTML.indexOf('challenge-platform') "
      "=== -1 ? 'YES' : 'NO'";

  /// GETs [favUrl] from inside the hidden WebView. Throws
  /// [UnsupportedError] with a readable message when the toggle
  /// does not go through (challenge page, expired session, or any
  /// other failure) — the caller then re-reads the submission page
  /// to confirm the state, or surfaces the message.
  static Future<void> toggleFavorite({
    required String host,
    required String favUrl,
  }) async {
    final String escaped = favUrl.replaceAll("'", r"\'");
    if (philomenaDesktopWebView) {
      final String script =
          '''
        (async () => {
          const post = (value) => window.desktopWebview.postMessage('${PhilomenaDesktopWebExecutor.channelName}', value);
          try {
            const res = await fetch('$escaped', {redirect: 'follow'});
            post('status:' + res.status);
          } catch (e) {
            post('error:' + e);
          }
        })();
      ''';
      final String result = await PhilomenaDesktopWebExecutor.run(
        host: host,
        script: script,
        readyScript: desktopReadyScript,
      );
      _logger.debug('Website fav toggle answered', {'result': result});
      _checkResult(result, favUrl);
      return;
    }
    final String script =
        '''
      (async () => {
        const post = (value) => ${PhilomenaWebExecutor.channelName}.postMessage(value);
        try {
          const res = await fetch('$escaped', {redirect: 'follow'});
          post('status:' + res.status);
        } catch (e) {
          post('error:' + e);
        }
      })();
    ''';
    final String result = await PhilomenaWebExecutor.run(script);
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
  }) async {
    final String result;
    if (philomenaDesktopWebView) {
      const String script =
          '''
        (async () => {
          const post = (value) => window.desktopWebview.postMessage('${PhilomenaDesktopWebExecutor.channelName}', value);
          try {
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
      );
    } else {
      const String script =
          '''
        (async () => {
          const post = (value) => ${PhilomenaWebExecutor.channelName}.postMessage(value);
          try {
            post('html:' + document.documentElement.outerHTML);
          } catch (e) {
            post('error:' + e);
          }
        })();
      ''';
      result = await PhilomenaWebExecutor.navigateAndRun(url, script);
    }
    _logger.debug('Website document read answered', {
      'url': url,
      'length': result.length,
    });
    return _checkDocumentResult(result, url);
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
