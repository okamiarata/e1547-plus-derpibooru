import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §954 (Okami 2026-12-24 10:21 CST Android:
/// «Tambien bilibili y anikoto muestran reproductor
/// nativo en vez de el de la app como le hiciste en
/// pc»): Anikoto's native mobile stage (§951) is
/// still uncompiled — the installed §937–§949 build
/// shows the MegaPlay site player — and Bilibili was
/// never admitted to the mobile native stage, so
/// Android showed its site player too. Bilibili now
/// joins: its desktop integrated route is pure Dart
/// (view API + playurl + buvid guest + mirror probe
/// §895/§896/§916), so the app player and controls
/// paint it on Android exactly as on PC. Desktop
/// references untouched; failed resolution falls
/// back to the isolated WebView, never black.
void main() {
  test('§954 Bilibili and Anikoto take the app player on mobile', () {
    expect(
      mobileNativeIntegratedUrl('https://www.bilibili.com/video/BV1DjmmzXEaG/'),
      isTrue,
    );
    expect(
      mobileNativeIntegratedUrl(
        'https://www.bilibili.com/video/BV1DjmmzXEaG?p=2',
      ),
      isTrue,
    );
    expect(
      mobileNativeIntegratedUrl('https://anikoto.cz/watch/x/ep-1'),
      isTrue,
    );
    expect(
      mobileNativeIntegratedUrl('https://anikototv.bz/watch/x/ep-1'),
      isTrue,
    );
    // Sisters already native stay native; the rest
    // keep their Android WebView until their verdict.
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
      mobileNativeIntegratedUrl('https://hanime.tv/videos/hentai/x'),
      isTrue,
    );
    expect(
      mobileNativeIntegratedUrl('https://anipm.pk/anime/x-1?ep=1'),
      isFalse,
    );
    expect(
      mobileNativeIntegratedUrl('https://hentaihaven.xxx/watch/x/'),
      isTrue, // §953 Haven native mobile
    );
    expect(
      mobileNativeIntegratedUrl('https://kick.com/somechannel'),
      isTrue,
    ); // §956
    expect(
      mobileNativeIntegratedUrl('https://www.youtube.com/watch?v=abc'),
      isFalse,
    );
  });

  test('§954 Bilibili leg is platform-free Dart, fallback honest', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    // The integrated stage gate is shared mobile/desktop.
    expect(video, contains('mobileNativeIntegratedUrl(_url)'));
    // Bilibili resolution: view API + playurl + buvid
    // guest + mirror probe, no desktop-only gate.
    expect(video, contains('case DesktopIntegratedKind.bilibili:'));
    expect(video, contains('_fetchBilibiliJson('));
    expect(video, contains('_pickBilibiliStream('));
    // Failed resolution on mobile loads the site
    // WebView instead of a black stage.
    expect(video, contains('void _integratedFallback()'));
    expect(video, contains('_ensureWebViewController();'));
  });
}
