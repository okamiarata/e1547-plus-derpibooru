import 'dart:io';

import 'package:e1547/post/data/furaffinity_web.dart';
import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §915 (Okami 2026-12-22 01:57 CST, §914 desktop:
/// «Anipm sigue sin estar embeded», settlar window
/// playing with subtitles): the §906 hidden-session
/// leg never fetched. Cloudflare's JSD script
/// (`/cdn-cgi/challenge-platform/scripts/jsd/main.js`)
/// rides solved pages too — the settlar embed body in
/// Okami's HAR carries it — so the bare
/// `challenge-platform` readiness marker read the
/// solved embed page as challenged, burned the full
/// 30 s wait at window creation and again at
/// navigation, and the leg's 25 s budget expired
/// into the §852 window every time.
void main() {
  test('§915 challenge probe excludes the JSD script', () {
    const String js = FurAffinityWebExecutor.cloudflareChallengeJs;
    // JSD path stripped before marker checks; real
    // interstitial markers still count.
    expect(js, contains("split('challenge-platform/scripts/jsd')"));
    expect(js, contains("indexOf('challenge-platform')"));
    expect(js, contains("indexOf('_cf_chl')"));
    expect(js, contains("indexOf('just a moment')"));
    // Desktop readiness is the shared probe, inverted.
    expect(FurAffinityWebExecutor.desktopReadyScript, "$js ? 'NO' : 'YES'");
  });

  test('§915 every hidden-session surface uses the probe', () {
    final String web = File(
      'lib/post/data/furaffinity_web.dart',
    ).readAsStringSync();
    // Definition + readiness + fav toggle + document
    // read poll + JSON fetch poll; no bare marker copy
    // outside the probe definition itself.
    expect('cloudflareChallengeJs'.allMatches(web).length, 5);
    expect("html.indexOf('challenge-platform')".allMatches(web).length, 0);
  });

  test('§915 embed-session leg shares in-flight + budget', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    // Stage + subtitle probe share one leg per embed.
    expect(video, contains('_aniPmSessionInFlight'));
    expect(video, contains('_fetchAniPmEmbedSessionOnce'));
    // Creation + navigation + fetch budget; §928
    // the failure outcome is classified
    // (failed-timeout / failed-javascript / …).
    expect(video, contains('Duration(seconds: 45)'));
    expect(video, contains('hiddenSessionFailureOutcome(error)'));
  });

  test('§915 Anikoto integrated via its own player probe', () {
    // Episode routes integrated; watch/series pages
    // are not players.
    expect(
      desktopIntegratedKind('https://anikoto.cz/watch/beastars-zyxna/ep-1'),
      DesktopIntegratedKind.anikoto,
    );
    expect(
      desktopIntegratedKind('https://anikoto.cz/watch/beastars-zyxna'),
      isNot(DesktopIntegratedKind.anikoto),
    );
    // Probe reads the playlist the player requested.
    expect(anikotoStreamProbeJs, contains('.m3u8'));
    expect(anikotoStreamProbeJs, contains('getEntriesByType'));
    expect(anikotoStreamProbeJs, contains("post('stream:'"));
    // Only https HLS answers count as a stream.
    expect(
      anikotoStreamFromProbe('stream:https://cdn.example/master.m3u8?t=x'),
      'https://cdn.example/master.m3u8?t=x',
    );
    expect(anikotoStreamFromProbe('error:none'), isNull);
    expect(anikotoStreamFromProbe('stream:blob:https://x/1'), isNull);
    expect(
      anikotoStreamFromProbe('stream:https://megaplay.buzz/stream/s-2/1/sub'),
      isNull,
    );
    // Wiring: hidden-session runner registered and
    // used by the integrated stage, window fallback
    // stays on failure.
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('DesktopIntegratedKind.anikoto'));
    expect(video, contains('websitePageScriptRunner'));
    expect(video, contains('anikotoStreamProbeJs'));
    final String host = File(
      'lib/post/widget/philomena_webview.dart',
    ).readAsStringSync();
    expect(host, contains('websitePageScriptRunner ??='));
  });
}
