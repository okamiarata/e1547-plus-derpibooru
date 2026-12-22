import 'dart:io';

import 'package:e1547/shared/data/media_headers.dart';
import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §924 (Okami 2026-12-22 11:08 CST, §922 desktop,
/// Tsugou no Yoi Sexfriend ep. 1 playing in the
/// §852 window: «Hentai Haven tampoco esta
/// embeded»): the §922 player-logic token route
/// named nothing on his desktop — verified only
/// against a synthetic token, first player.php
/// iframe only, one decode order, failure detail
/// discarded — and its performance fallback still
/// ran under §902 silence without the §923
/// muted-playback start, naming the largest
/// iframe back even when readable in place.
/// §924 log (Okami 2026-12-22 11:11 CST): the
/// exported log carried no Integrated lines at
/// all — they were debug and release logs from
/// info, so they never reached the file.
void main() {
  const String watch =
      'https://hentaihaven.xxx/watch/tsugou-no-yoi-sexfriend/episode-1/';

  test('§924 probe shares §923 muted playback', () {
    // Native play restored, volume 0 (hiddenProbeMutedPlayJs),
    // extended into every readable player frame.
    expect(hentaiHavenStreamProbeJs, contains('startMuted'));
    expect(hentaiHavenStreamProbeJs, contains('startMutedEverywhere'));
    expect(hentaiHavenStreamProbeJs, contains('win.HTMLMediaElement'));
    expect(hentaiHavenStreamProbeJs, contains('v.volume = 0'));
    expect(hentaiHavenStreamProbeJs, contains('reanudar'));
    // DOM/state scan like §923 Anikoto.
    expect(hentaiHavenStreamProbeJs, contains('streamInText'));
    expect(hentaiHavenStreamProbeJs, contains('getEntriesByType'));
    expect(hentaiHavenStreamProbeJs, contains('havenclick.com'));
  });

  test('§924 token route is tolerant and diagnostic', () {
    expect(hentaiHavenStreamProbeJs, contains('x-secure-token'));
    expect(hentaiHavenStreamProbeJs, contains('payloadFromToken'));
    // Both decode orders at every depth, not §922's one.
    expect(hentaiHavenStreamProbeJs, contains('[rot13, b64decode]'));
    expect(hentaiHavenStreamProbeJs, contains('depth < 8'));
    // Token hunted beyond the first player.php iframe,
    // api answer scanned recursively, route retried
    // while polling.
    expect(hentaiHavenStreamProbeJs, contains('candidates.slice(0, 4)'));
    expect(hentaiHavenStreamProbeJs, contains('streamInValue'));
    expect(hentaiHavenStreamProbeJs, contains('i % 20 === 0'));
    expect(
      hentaiHavenStreamProbeJs,
      contains("post('error:none-' + apiDetail)"),
    );
    for (final String detail in [
      'no-player',
      'no-token',
      'decode',
      'api-empty',
      'api-status-',
    ]) {
      expect(hentaiHavenStreamProbeJs, contains(detail), reason: detail);
    }
    // Token route still precedes the performance probe.
    expect(
      hentaiHavenStreamProbeJs.indexOf('playerApiStream'),
      lessThan(hentaiHavenStreamProbeJs.indexOf('getEntriesByType')),
    );
  });

  test('§924 only cross-origin player iframe is named back', () {
    expect(
      hentaiHavenStreamProbeJs,
      contains('if (frame.contentDocument) continue;'),
    );
    expect(hentaiHavenStreamProbeJs, contains("post('iframe:'"));
    expect(hentaiHavenStreamProbeJs, contains('i === 20'));
    expect(hentaiHavenStreamProbeJs, contains('i < 120'));
    // Route unchanged: watch/R34 integrated, home not.
    expect(desktopIntegratedKind(watch), DesktopIntegratedKind.hentaiHaven);
    expect(desktopIntegratedKind('https://hentaihaven.xxx/'), isNull);
  });

  test('§924 answers parse and detail reaches the log', () {
    expect(
      hentaiHavenStreamFromProbe(
        'stream-api:https://octopusmanifest.org/abc/playlist.m3u8',
      ),
      'https://octopusmanifest.org/abc/playlist.m3u8',
    );
    expect(hentaiHavenStreamFromProbe('error:none-no-token'), isNull);
    expect(hentaiHavenStreamFromProbe('error:none-api-empty'), isNull);
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('HentaiHavenIntegrated probe leg'));
    // Second leg keeps the probe detail, not a flattening.
    expect(video, contains("}-iframe'"));
    // Haven CDN family headers from §922 stay.
    final Map<String, String>? headers = mediaHttpHeaders(
      'https://octopusmanifest.org/abc/playlist.m3u8',
    );
    expect(headers?['Referer'], 'https://hentaihaven.xxx/');
    expect(headers?['Origin'], 'https://hentaihaven.xxx');
  });

  test('§924 outcome lines survive the release log level', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    final String desktop = File(
      'lib/post/data/philomena_desktop.dart',
    ).readAsStringSync();
    final String initialize = File(
      'lib/app/data/initialize.dart',
    ).readAsStringSync();
    // Release threshold is info; debug never exports.
    expect(initialize, contains('kDebugMode ? LogLevel.debug : LogLevel.info'));
    for (final String event in [
      'AniPmIntegrated embed leg',
      'AniPmIntegrated embed-session leg',
      'AnikotoIntegrated probe leg',
      'HanimeIntegrated probe leg',
      'HentaiHavenIntegrated probe leg',
      'EpisodeHtmlIntegrated leg',
      'BilibiliIntegrated mirror probe',
      'VideoOpenTiming integrated',
    ]) {
      expect(video, contains(".info('$event'"), reason: event);
      expect(video, isNot(contains(".debug('$event'")), reason: event);
    }
    expect(desktop, contains(".info('Hidden web session leg'"));
    expect(desktop, isNot(contains(".debug('Hidden web session leg'")));
  });
}
