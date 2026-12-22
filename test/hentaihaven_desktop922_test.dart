import 'dart:io';

import 'package:e1547/shared/data/media_headers.dart';
import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §922 (Okami 2026-12-22 10:16 CST, §918 desktop,
/// Idol Sister ep. 1 playing in the §852 window:
/// «Hentai haven aun no esta embeded»): the §918
/// probe waited for the hidden player to request
/// its playlist, but §902 silence neutralises
/// play() and pauses media on an interval — the
/// havenclick preroll never finishes, the manifest
/// is never requested, and every episode fell back
/// outside. The site player's own route needs no
/// playback: player.php iframe → x-secure-token
/// (sha512-, 3× rot13→base64, JSON {en, iv}) →
/// POST player-logic/api.php
/// action=zarat_get_data_player_ajax → sources
/// m3u8 on octopusmanifest.org / master-lengs.org,
/// which §918 also handed mpv bare (no
/// Referer/Origin/Firefox agent).
void main() {
  const String watch = 'https://hentaihaven.xxx/watch/idol-sister/episode-1/';

  test('§922 probe runs player-logic token route first', () {
    expect(hentaiHavenStreamProbeJs, contains('x-secure-token'));
    // §924: token hunted in every player frame, not
    // only the first player.php iframe.
    expect(hentaiHavenStreamProbeJs, contains("indexOf('player')"));
    expect(hentaiHavenStreamProbeJs, contains('zarat_get_data_player_ajax'));
    expect(hentaiHavenStreamProbeJs, contains("new URL('api.php'"));
    expect(hentaiHavenStreamProbeJs, contains("post('stream-api:'"));
    // Token route precedes the §918 performance probe,
    // which stays as the fallback (R34 may differ).
    expect(
      hentaiHavenStreamProbeJs.indexOf('playerApiStream'),
      lessThan(hentaiHavenStreamProbeJs.indexOf('getEntriesByType')),
    );
    expect(hentaiHavenStreamProbeJs, contains('havenclick.com'));
    // Route unchanged: watch/R34 integrated, home not.
    expect(desktopIntegratedKind(watch), DesktopIntegratedKind.hentaiHaven);
    expect(desktopIntegratedKind('https://hentaihaven.xxx/'), isNull);
  });

  test('§922 stream-api answers parse like stream answers', () {
    expect(
      hentaiHavenStreamFromProbe(
        'stream-api:https://octopusmanifest.org/abc/playlist.m3u8',
      ),
      'https://octopusmanifest.org/abc/playlist.m3u8',
    );
    expect(
      hentaiHavenStreamFromProbe(
        'stream:https://master-lengs.org/api/v3/hh/x/master.m3u8?hash=y',
      ),
      'https://master-lengs.org/api/v3/hh/x/master.m3u8?hash=y',
    );
    expect(
      hentaiHavenStreamFromProbe(
        'stream-api:https://cdn.havenclick.com/ad.m3u8',
      ),
      isNull,
    );
    expect(hentaiHavenStreamFromProbe('error:none'), isNull);
  });

  test('§922 Haven CDN family carries site-player headers', () {
    for (final String url in [
      'https://octopusmanifest.org/abc/playlist.m3u8',
      'https://master-lengs.org/api/v3/hh/x/master.m3u8?hash=y',
      'https://cdn.hentaihaven.xxx/videos/master.m3u8?t=x',
    ]) {
      final Map<String, String>? headers = mediaHttpHeaders(url);
      expect(headers?['Referer'], 'https://hentaihaven.xxx/', reason: url);
      expect(headers?['Origin'], 'https://hentaihaven.xxx', reason: url);
      expect(headers?['User-Agent'], contains('Firefox'), reason: url);
      expect(headers?['User-Agent'], isNot(contains('Mobile')), reason: url);
    }
    expect(isHentaiHavenMediaHost('octopusmanifest.org'), isTrue);
    expect(isHentaiHavenMediaHost('master-lengs.org'), isTrue);
    expect(isHentaiHavenMediaHost('example.org'), isFalse);
    // Sisters keep their shapes.
    expect(
      mediaHttpHeaders('https://hanime-cdn.com/v/master.m3u8')?['Referer'],
      'https://hanime.tv/',
    );
  });

  test('§922 probe error outcomes reach the log honestly', () {
    final String runner = File(
      'lib/post/data/furaffinity_web.dart',
    ).readAsStringSync();
    // error:<outcome> is the probe's answer, not a
    // transport throw (§917/§918 logged «failed»).
    expect(runner, isNot(contains("'Website page script failed")));
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains("'stream-api'"));
    expect(video, contains('HentaiHavenIntegrated probe leg'));
  });
}
