import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §951 (Okami 2026-12-24 10:02 CST Android, flechita
/// Anikoto: «en horizontal no aparece nada», vertical
/// video pequeño con controles originales CC/cámara/
/// gear duplicados; 10:04 CST pantalla completa:
/// video cuadrado/recortado y chips persistentes):
/// Anikoto takes the mobile native integrated stage
/// like Twitch/Picarto/HentaiLa (§929), flechita and
/// fullscreen share the Figma stage §936 (contained
/// uncropped over blurred fill, app controls only,
/// chips below the stage auto-hiding), and the
/// WebView fallback keeps one platform-view identity
/// across rotation instead of going black.
void main() {
  test('§951 Anikoto native integrated on Android, siblings stay', () {
    expect(
      mobileNativeIntegratedUrl('https://anikoto.cz/watch/x/ep-1'),
      isTrue,
    );
    expect(
      mobileNativeIntegratedUrl('https://anikototv.bz/watch/x/ep-1'),
      isTrue,
    );
    // §929 references unchanged.
    expect(mobileNativeIntegratedUrl('https://picarto.tv/somechannel'), isTrue);
    expect(
      mobileNativeIntegratedUrl('https://www.twitch.tv/somechannel'),
      isTrue,
    );
    expect(
      mobileNativeIntegratedUrl('https://hentaila.com/media/example/1'),
      isTrue,
    );
    // Siblings keep the Android WebView until verdict.
    expect(
      mobileNativeIntegratedUrl('https://anipm.pk/anime/x-1?ep=1'),
      isFalse,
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
  });

  test('§951 fill stage: blurred fill, contained, no duplicate bar', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains("'playback-fullscreen-blurred-fill'"));
    expect(video, contains("'playback-fullscreen-video'"));
    expect(video, contains('fit: BoxFit.contain'));
    expect(video, contains('fit: BoxFit.cover'));
    // VideoBar only outside fill (detail §913).
    expect(video, contains('if (!widget.fill)'));
    // Chips auto-hide in fill, tap reveals.
    expect(video, contains('_scheduleFillChromeHide'));
    expect(video, contains('_revealFillChrome'));
    // Fallback WebView identity stable across rotation.
    expect(video, contains("ValueKey<String>('embedded-fill')"));
    // Integrated fill stage fills the area, not 16:9 box.
    expect(video, contains('showIntegrated'));
    // One general blurred background: poster fallback,
    // chips above the bar reserve, auto-hiding.
    expect(video, contains('fillBackgroundUrl'));
    expect(video, contains('fillBottomInset'));
    final String playlist = File(
      'lib/studio/widget/playlist.dart',
    ).readAsStringSync();
    expect(playlist, contains('_FullscreenBlurBackground'));
    // Title/bar paint no fondo of their own expanded.
    expect(playlist, contains('elevation: expanded ? 0 : 8'));
    expect(playlist, isNot(contains('Color(0xB3000000)')));
  });
}
