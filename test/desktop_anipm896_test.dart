import 'dart:io';

import 'package:e1547/shared/data/custom_hosts.dart';
import 'package:e1547/shared/data/media_headers.dart';
import 'package:e1547/shared/data/video_embed.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §896 (Okami 2026-12-21 20:49-20:54 CST, §895):
/// Bilibili still opened outside the app and pausing
/// opened the watch page with a login modal; AniPM
/// played nothing, marked guest, and its reconnect
/// sign-in was black on phone and PC.
void main() {
  test('§896 Bilibili buvid guest cookie from finger/spi', () {
    expect(
      bilibiliBuvidCookieFromSpi({
        'code': 0,
        'data': {'b_3': 'ABC-123infoc', 'b_4': 'DEF==/x+y'},
      }),
      'buvid3=ABC-123infoc; buvid4=DEF==/x+y',
    );
    expect(
      bilibiliBuvidCookieFromSpi({
        'data': {'b_3': 'only3'},
      }),
      'buvid3=only3',
    );
    // A changed/hostile answer never smuggles cookies.
    expect(
      bilibiliBuvidCookieFromSpi({
        'data': {'b_3': 'x; SESSDATA=evil'},
      }),
      isNull,
    );
    expect(bilibiliBuvidCookieFromSpi({'code': -412}), isNull);
    expect(bilibiliBuvidSpiUrl, contains('finger/spi'));
  });

  test('§896 embed window stays on its player host', () {
    bool allowed(String launch, String request) =>
        desktopEmbedNavigationAllowed(
          pageUrl: 'https://www.bilibili.com/video/BV1DjmmzXEaG/',
          launchUrl: launch,
          requestUrl: request,
        );
    const String player =
        'https://player.bilibili.com/player.html'
        '?isOutside=true&bvid=BV1DjmmzXEaG';
    // Pause click-through to the watch page: refused.
    expect(
      allowed(player, 'https://www.bilibili.com/video/BV1DjmmzXEaG/'),
      isFalse,
    );
    expect(allowed(player, player), isTrue);
    // Siblings: official embeds keep their host too.
    expect(
      allowed(
        'https://www.youtube.com/embed/abc',
        'https://www.youtube.com/watch?v=abc',
      ),
      isFalse,
    );
    expect(
      allowed('https://player.twitch.tv/?channel=x', 'https://www.twitch.tv/x'),
      isFalse,
    );
    expect(
      allowed(
        'https://embed.settlar.io/embed/v1?t=x',
        'https://anipm.pk/anime/one-piece-1642?ep=1',
      ),
      isFalse,
    );
    // Episode pages keep the §710 family rule.
    expect(
      desktopEmbedNavigationAllowed(
        pageUrl: 'https://hentaihaven.xxx/watch/example/',
        launchUrl: 'https://hentaihaven.xxx/watch/example/',
        requestUrl: 'https://hentaihaven.xxx/watch/other/',
      ),
      isTrue,
    );
    expect(
      desktopEmbedNavigationAllowed(
        pageUrl: 'https://hentaihaven.xxx/watch/example/',
        launchUrl: 'https://hentaihaven.xxx/watch/example/',
        requestUrl: 'https://stripchat.com/x',
      ),
      isFalse,
    );
  });

  test('§896 AniPM session proof is /api/auth/me', () {
    expect(aniPmAuthMeSignedIn({'user': null}), isFalse);
    expect(aniPmAuthMeSignedIn({'user': {}}), isFalse);
    expect(
      aniPmAuthMeSignedIn({
        'user': {'id': 1, 'name': 'Okami'},
      }),
      isTrue,
    );
    expect(aniPmAuthMeSignedIn(null), isFalse);
    // Generic marker scan never lights AniPM guest.
    expect(
      customHostCaptureSessionReady(
        cookies: const {'session': 'guest'},
        pageHtml: 'logout account profile',
        host: 'anipm.pk',
      ),
      isFalse,
    );
  });

  test('§896 blank capture page detection + recovery', () {
    expect(streamingCapturePageBlank(''), isTrue);
    expect(streamingCapturePageBlank('  \n '), isTrue);
    expect(
      streamingCapturePageBlank(
        'Sign in to AniPM with Google Discord Apple or email',
      ),
      isFalse,
    );
    expect(
      streamingCaptureBlankRecoveryPolls,
      lessThan(streamingCaptureBlankBannerPolls),
    );
    expect(streamingCaptureRecoveryScript, contains('serviceWorker'));
    expect(streamingCaptureRecoveryScript, contains('caches.delete'));
    // Recovery never touches storage/cookies: the
    // session being reconnected lives there.
    expect(streamingCaptureRecoveryScript, isNot(contains('localStorage')));
    expect(streamingCaptureRecoveryScript, isNot(contains('cookie')));
  });

  test('§896 settlar media carries embed Origin', () {
    final Map<String, String>? headers = mediaHttpHeaders(
      'https://media.settlar.io/v1/object/x',
    );
    expect(headers?['Origin'], 'https://embed.settlar.io');
    // §906 supersedes the Referer: HAR media legs
    // carry Origin and no Referer.
    expect(headers?.containsKey('Referer'), isFalse);
  });

  test('§896 wiring: buvid legs, load-error fallback, capture guard', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('_fetchBilibiliJson'));
    expect(video, contains('bilibiliBuvidCookieFromSpi'));
    expect(video, contains('player.loadErrors.listen'));
    expect(video, contains('desktopEmbedNavigationAllowed'));
    expect(video, contains('Sec-Fetch-Site'));
    final String capture = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    expect(capture, contains('aniPmSessionAuthenticated(cookies)'));
    expect(capture, contains('streamingCapturePageBlank'));
    expect(capture, contains('clearCloudflareCookiesForHost'));
    expect(capture, contains('onWebResourceError'));
  });
}
