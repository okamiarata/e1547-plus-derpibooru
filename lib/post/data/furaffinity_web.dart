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
      _checkResult(result);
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
    _checkResult(result);
  }

  static void _checkResult(String result) {
    if (result.startsWith('status:')) {
      final int status = int.tryParse(result.substring('status:'.length)) ?? 0;
      if (status >= 200 && status < 300) return;
      if (status == 403) {
        throw UnsupportedError(
          'FurAffinity refused the fav toggle (403). $furAffinityChallengeHelp',
        );
      }
      throw UnsupportedError(
        'FurAffinity answered the fav toggle with status $status.',
      );
    }
    throw UnsupportedError('Website fav toggle failed ($result).');
  }
}
