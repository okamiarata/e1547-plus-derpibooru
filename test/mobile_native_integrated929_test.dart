import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §929 (Okami 2026-12-23 09:49 CST: «A twitch,
/// picarto y hentaila si dejalos como estan ya que
/// esos si se lograron integrar correctamente, de
/// hecho si eso que hiciste en esas fuentes en
/// escritorio se puede replicar en android mejor»):
/// desktop Twitch/Picarto/HentaiLa untouched; on
/// mobile those three take the same native
/// integrated stage (resolved stream + app player),
/// with the site-player WebView as honest fallback.
/// AniPM/Anikoto/Hanime/Haven keep Android WebView.
void main() {
  test('§929 mobile native integrated only for the three confirmed', () {
    expect(
      mobileNativeIntegratedUrl('https://www.twitch.tv/somechannel'),
      isTrue,
    );
    expect(
      mobileNativeIntegratedUrl('https://www.twitch.tv/videos/123'),
      isTrue,
    );
    expect(mobileNativeIntegratedUrl('https://picarto.tv/somechannel'), isTrue);
    expect(
      mobileNativeIntegratedUrl('https://hentaila.com/media/example/1'),
      isTrue,
    );
    // Siblings keep the Android WebView player.
    expect(
      mobileNativeIntegratedUrl('https://anipm.pk/anime/x-1?ep=1'),
      isFalse,
    );
    // §951: Anikoto joined the mobile native stage.
    expect(
      mobileNativeIntegratedUrl('https://anikoto.cz/watch/x/ep-1'),
      isTrue,
    );
    // §952: Hanime joined the mobile native stage.
    expect(
      mobileNativeIntegratedUrl('https://hanime.tv/videos/hentai/x'),
      isTrue,
    );
    expect(
      mobileNativeIntegratedUrl('https://hentaihaven.xxx/watch/x/'),
      isTrue, // §953 Haven native mobile
    );
    // §956: Kick joined the mobile native stage.
    expect(mobileNativeIntegratedUrl('https://kick.com/somechannel'), isTrue);
    // §954: Bilibili joined the mobile native stage.
    expect(
      mobileNativeIntegratedUrl('https://www.bilibili.com/video/BV1DjmmzXEaG/'),
      isTrue,
    );
    expect(
      mobileNativeIntegratedUrl('https://www.youtube.com/watch?v=abc'),
      isFalse,
    );
  });

  test('§929 stage wiring: integrated first, WebView fallback on mobile', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('mobileNativeIntegratedUrl(_url)'));
    expect(video, contains('void _integratedFallback()'));
    // Desktop fallback stays the §852 window.
    expect(video, contains('_acquireDesktopWindow();'));
    // Mobile fallback creates/loads the site WebView.
    expect(video, contains('_ensureWebViewController();'));
    // Failed entry shows the WebView, not a black stage.
    expect(video, contains('!(_desktopIntegrated?.failed ?? false)'));
  });
}
