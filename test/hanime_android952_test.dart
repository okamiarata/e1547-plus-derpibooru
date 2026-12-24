import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §952 (Okami 2026-12-24 10:17 CST Android Hanime:
/// «En hanime ya hay avance, ya no se queda atorado en
/// el thumbnail, sale el anuncio, pero despues del
/// anuncio se queda en negro pero si se oye el
/// audio», expanded with no blur and the site chat
/// avatar over the stage): Hanime takes the mobile
/// native integrated stage like Anikoto §951 — the
/// hidden-session probe (§917/§932/§948) resolves the
/// stream, the app player paints the single general
/// blur §951, no ad/poster/chat avatar. The WebView
/// fallback watchdog re-isolates a main video that
/// mounts outside the ad-era box (audio-only black
/// stage) and hides the late chat bubble.
void main() {
  test('§952 Hanime native integrated on Android, siblings stay', () {
    expect(
      mobileNativeIntegratedUrl('https://hanime.tv/videos/hentai/x'),
      isTrue,
    );
    // References and §951 Anikoto unchanged.
    expect(mobileNativeIntegratedUrl('https://picarto.tv/somechannel'), isTrue);
    expect(
      mobileNativeIntegratedUrl('https://www.twitch.tv/somechannel'),
      isTrue,
    );
    expect(
      mobileNativeIntegratedUrl('https://hentaila.com/media/example/1'),
      isTrue,
    );
    expect(
      mobileNativeIntegratedUrl('https://anikoto.cz/watch/x/ep-1'),
      isTrue,
    );
    // AniPM/Haven keep the Android WebView until verdict.
    expect(
      mobileNativeIntegratedUrl('https://anipm.pk/anime/x-1?ep=1'),
      isFalse,
    );
    expect(
      mobileNativeIntegratedUrl('https://hentaihaven.xxx/watch/x/'),
      isTrue, // §953 Haven native mobile
    );
    // The integrated route is the §917 probe kind.
    expect(
      desktopIntegratedKind('https://hanime.tv/videos/hentai/x'),
      DesktopIntegratedKind.hanime,
    );
  });

  test('§952 fallback isolation: post-ad watchdog, no chat avatar', () {
    final String? js = episodePlayerIsolationJs(
      'https://hanime.tv/videos/hentai/example-1',
    );
    expect(js, isNotNull);
    // Chat/support bubble hidden, late mounts included.
    expect(js, contains('hideChat'));
    expect(js, contains('[class*="chat" i]'));
    // Playing video outside the ad-era box re-isolates;
    // a playing video never stays hidden/behind poster.
    expect(js, contains('post-ad watchdog'));
    expect(js, contains('box.contains(v)'));
    expect(js, contains("v.style.visibility = 'visible'"));
    // §932 ad close and §948 poster shapes kept.
    expect(js, contains('close ad'));
    expect(js, contains('aria-label*="play"'));
  });

  test('§952 isolation JS parses', () async {
    final String js = episodePlayerIsolationJs(
      'https://hanime.tv/videos/hentai/example-1',
    )!;
    final Directory dir = await Directory.systemTemp.createTemp('h952');
    final File f = File('${dir.path}/isolation.js');
    await f.writeAsString(js);
    final ProcessResult r = await Process.run('node', ['--check', f.path]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
  });
}
