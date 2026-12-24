import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §953 (Okami 2026-12-24 10:19 CST Android: «Hentai
/// haven en android tambien se reproduce pero sale
/// descentrado el video», detail shifted right with
/// original controls/HD, chat avatar and no blur;
/// autorización expresa 11:49 CST para continuar):
/// Haven joins the mobile native stage like
/// Anikoto/Hanime/Bilibili — hidden-session probe
/// §918 resolves the stream, the app player paints
/// it centered/contained over the single general
/// blur §951. Episode and R34 both native; failed
/// resolution falls back to the isolated WebView,
/// recentered and without the avatar, never black.
void main() {
  test('§953 Haven episode and R34 take the app player on mobile', () {
    expect(
      mobileNativeIntegratedUrl('https://hentaihaven.xxx/watch/x/'),
      isTrue,
    );
    expect(
      mobileNativeIntegratedUrl('https://hentaihaven.xxx/rule34/video/x/'),
      isTrue,
    );
    expect(
      desktopIntegratedKind('https://hentaihaven.xxx/watch/x/'),
      DesktopIntegratedKind.hentaiHaven,
    );
    // Sisters already native stay native; AniPM keeps
    // its Android WebView until its own verdict.
    expect(mobileNativeIntegratedUrl('https://picarto.tv/somechannel'), isTrue);
    expect(
      mobileNativeIntegratedUrl('https://anikoto.cz/watch/x/ep-1'),
      isTrue,
    );
    expect(
      mobileNativeIntegratedUrl('https://hanime.tv/videos/hentai/x'),
      isTrue,
    );
    expect(
      mobileNativeIntegratedUrl('https://www.bilibili.com/video/BV1DjmmzXEaG/'),
      isTrue,
    );
    expect(
      mobileNativeIntegratedUrl('https://anipm.pk/anime/x-1?ep=1'),
      isFalse,
    );
    expect(
      mobileNativeIntegratedUrl('https://www.youtube.com/watch?v=abc'),
      isFalse,
    );
  });

  test('§953 Haven probe leg shared, fallback recentered no avatar', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    final String embed = File(
      'lib/shared/data/video_embed.dart',
    ).readAsStringSync();
    // Integrated stage gate is shared mobile/desktop,
    // Haven probe named in the log either platform.
    expect(video, contains('mobileNativeIntegratedUrl(_url)'));
    expect(video, contains('hentaiHavenStreamProbeJs'));
    expect(video, contains('HentaiHavenIntegrated probe leg'));
    // Failed resolution on mobile loads the isolated
    // site WebView instead of a black stage.
    expect(video, contains('void _integratedFallback()'));
    expect(video, contains('_ensureWebViewController();'));
    // Fallback isolation: centering box + chat avatar
    // watchdog, so the shifted site player recenters
    // and the bubble never paints over it.
    expect(embed, contains('display:flex;align-items:center'));
    expect(embed, contains('function hideChat()'));
  });
}
