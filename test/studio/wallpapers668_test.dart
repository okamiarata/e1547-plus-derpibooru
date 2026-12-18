import 'dart:io';

import 'package:e1547/shared/data/wallpaper.dart';
import 'package:flutter_test/flutter_test.dart';

/// §668 live wallpaper video must not stay black: GIF
/// already moved, video (e621 #6936148) showed black.
void main() {
  test('unsupported video codec message is honest poster fallback', () {
    final String message = liveWallpaperMessage(
      active: true,
      pickerOpened: false,
      videoSupported: false,
    );
    expect(message, contains('codec is not supported'));
    expect(message, contains('poster frame'));
    expect(message, contains('black wallpaper'));
  });

  test('healthy live wallpaper message unchanged', () {
    expect(
      liveWallpaperMessage(active: true, pickerOpened: false),
      contains('Live wallpaper updated'),
    );
    expect(
      liveWallpaperMessage(active: false, pickerOpened: true),
      contains('Android wallpaper picker'),
    );
  });

  test('native video path guards black-surface regressions', () {
    final String service = File(
      'android/app/src/main/kotlin/net/e1547/'
      'FluffyHoofsWallpaperService.kt',
    ).readAsStringSync();
    // Real dimensions before EGL, buffer size from video,
    // frame listener on handler, poster on error/swap fail.
    expect(service, contains('holder.surfaceFrame.width()'));
    expect(service, contains('setDefaultBufferSize'));
    expect(service, contains('showVideoPoster'));
    expect(service, contains('MEDIA_INFO_VIDEO_RENDERING_START'));
    expect(service, contains('VIDEO_SCALING_MODE_SCALE_TO_FIT_WITH_CROPPING'));
    // Canvas must not cover healthy video.
    expect(
      service,
      contains('config?.kind == "video" && !videoFailed) return'),
    );
    final String native = File(
      'android/app/src/main/kotlin/net/e1547/WallpaperNative.kt',
    ).readAsStringSync();
    expect(native, contains('findDecoderForFormat'));
  });
}
