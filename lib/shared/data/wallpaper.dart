import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:e1547/shared/data/media_headers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// §399: "Set as background" for images (Gallery post,
/// Creator comic/template, Feeds item). Android sets the
/// home+lock wallpaper through WallpaperManager; desktop
/// saves the image under Pictures/FluffyHoofs and asks the
/// desktop environment to use it (GNOME/KDE/XFCE on Linux,
/// SystemParametersInfo on Windows, Finder on macOS).
/// Platforms that cannot do it (iOS, web, unknown Linux
/// desktops) say so honestly instead of pretending.
class WallpaperResult {
  const WallpaperResult({required this.success, required this.message});

  final bool success;
  final String message;
}

const MethodChannel _wallpaperChannel = MethodChannel('fluffyhoof/appearance');

bool wallpaperImageUrl(String? url) {
  if (url == null || url.isEmpty) return false;
  final String path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
  return const {
    '.jpg',
    '.jpeg',
    '.png',
    '.webp',
    '.bmp',
    '.gif',
  }.any(path.endsWith);
}

/// Linux desktop commands tried in order for [path].
List<List<String>> linuxWallpaperCommands(String path) => [
  ['plasma-apply-wallpaperimage', path],
  [
    'gsettings',
    'set',
    'org.gnome.desktop.background',
    'picture-uri',
    'file://$path',
  ],
  [
    'gsettings',
    'set',
    'org.gnome.desktop.background',
    'picture-uri-dark',
    'file://$path',
  ],
  [
    'xfconf-query',
    '-c',
    'xfce4-desktop',
    '-p',
    '/backdrop/screen0/monitor0/workspace0/last-image',
    '-s',
    path,
  ],
];

String wallpaperUnsupportedMessage(TargetPlatform platform) =>
    switch (platform) {
      TargetPlatform.iOS =>
        'This platform does not let apps set the wallpaper. Export or '
            'share the image, then set it from Photos.',
      _ =>
        'Setting the background is not supported on this '
            'platform. Export the image and set it from your '
            'system settings.',
    };

Future<WallpaperResult> setBackgroundFromUrl(
  String url, {
  String title = 'image',
}) async {
  if (!wallpaperImageUrl(url)) {
    return const WallpaperResult(
      success: false,
      message: 'This is not a still image that can be a background.',
    );
  }
  try {
    final Response<List<int>> response = await Dio().get<List<int>>(
      url,
      options: Options(
        responseType: ResponseType.bytes,
        headers: mediaHttpHeaders(url),
      ),
    );
    final List<int>? bytes = response.data;
    if (bytes == null || bytes.isEmpty) {
      return const WallpaperResult(
        success: false,
        message: 'Could not download the image to set as background.',
      );
    }
    final String ext = Uri.parse(url).path.split('.').last.toLowerCase();
    return await setBackgroundFromBytes(
      Uint8List.fromList(bytes),
      filename: '$title.$ext',
    );
  } on Object catch (error) {
    return WallpaperResult(
      success: false,
      message: 'Could not download the image: $error',
    );
  }
}

Future<WallpaperResult> setBackgroundFromFile(
  String path, {
  String target = 'both',
  String fit = 'cover',
  double blur = 0,
  double dim = 0,
}) async {
  try {
    final Uint8List bytes = await File(path).readAsBytes();
    return await setBackgroundFromBytes(
      bytes,
      filename: path.split(Platform.pathSeparator).last,
      target: target,
      fit: fit,
      blur: blur,
      dim: dim,
    );
  } on Object catch (error) {
    return WallpaperResult(
      success: false,
      message: 'Could not read the image: $error',
    );
  }
}

Future<WallpaperResult> setBackgroundFromBytes(
  Uint8List bytes, {
  required String filename,
  String target = 'both',
  String fit = 'cover',
  double blur = 0,
  double dim = 0,
}) async {
  if (Platform.isAndroid) {
    try {
      final bool ok =
          await _wallpaperChannel.invokeMethod<bool>('setWallpaper', {
            'bytes': bytes,
            'target': target,
            'fit': fit,
            'blur': blur,
            'dim': dim,
          }) ??
          false;
      return WallpaperResult(
        success: ok,
        message: ok
            ? switch (target) {
                'home' => 'Background set (home screen).',
                'lock' => 'Background set (lock screen).',
                _ => 'Background set (home and lock screen).',
              }
            : 'Android refused to set the wallpaper.',
      );
    } on Object catch (error) {
      return WallpaperResult(
        success: false,
        message: 'Could not set the wallpaper: $error',
      );
    }
  }
  if (Platform.isIOS) {
    return WallpaperResult(
      success: false,
      message: wallpaperUnsupportedMessage(TargetPlatform.iOS),
    );
  }
  if (!Platform.isLinux && !Platform.isWindows && !Platform.isMacOS) {
    return WallpaperResult(
      success: false,
      message: wallpaperUnsupportedMessage(defaultTargetPlatform),
    );
  }
  // Desktop blur/dim are baked into a PNG copy; fit is the
  // desktop environment's own setting (honest limit), and
  // animated GIF/video need a per-desktop live helper, so
  // they are not faked here.
  Uint8List desktopBytes = bytes;
  String desktopFilename = filename;
  if (blur > 0 || dim > 0) {
    final Uint8List? processed = await _processDesktopWallpaper(
      bytes,
      blur: blur,
      dim: dim,
    );
    if (processed != null) {
      desktopBytes = processed;
      desktopFilename = '${filename.split('.').first}.png';
    }
  }
  // Desktop: save under Pictures/FluffyHoofs first, so the
  // file survives and the honest fallback can name it.
  final String home =
      Platform.environment['HOME'] ??
      Platform.environment['USERPROFILE'] ??
      Directory.systemTemp.path;
  final Directory dir = Directory(
    '$home${Platform.pathSeparator}Pictures'
    '${Platform.pathSeparator}FluffyHoofs',
  );
  final String safe = desktopFilename.replaceAll(RegExp(r'[^\w.\-]+'), '_');
  final File file = File('${dir.path}${Platform.pathSeparator}$safe');
  try {
    await dir.create(recursive: true);
    await file.writeAsBytes(desktopBytes, flush: true);
  } on Object catch (error) {
    return WallpaperResult(
      success: false,
      message: 'Could not save the background image: $error',
    );
  }
  final bool applied = await _applyDesktopWallpaper(file.path);
  return WallpaperResult(
    success: applied,
    message: applied
        ? 'Desktop background set.'
        : 'Saved to ${file.path}, but this desktop did not '
              'accept it automatically. Set it from your '
              'system background settings.',
  );
}

Future<Uint8List?> _processDesktopWallpaper(
  Uint8List bytes, {
  required double blur,
  required double dim,
}) async {
  try {
    final ui.Codec codec = await ui.instantiateImageCodec(bytes);
    final ui.FrameInfo frame = await codec.getNextFrame();
    final ui.Image image = frame.image;
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final ui.Canvas canvas = ui.Canvas(recorder);
    final ui.Paint paint = ui.Paint();
    if (blur > 0) {
      final double sigma = blur.clamp(0, 1) * 24;
      paint.imageFilter = ui.ImageFilter.blur(
        sigmaX: sigma,
        sigmaY: sigma,
        tileMode: ui.TileMode.clamp,
      );
    }
    canvas.drawImage(image, ui.Offset.zero, paint);
    if (dim > 0) {
      canvas.drawRect(
        ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        ui.Paint()
          ..color = ui.Color.fromRGBO(0, 0, 0, dim.clamp(0, 0.85).toDouble()),
      );
    }
    final ui.Image output = await recorder.endRecording().toImage(
      image.width,
      image.height,
    );
    final ByteData? data = await output.toByteData(
      format: ui.ImageByteFormat.png,
    );
    return data?.buffer.asUint8List();
  } on Object {
    return null;
  }
}

Future<bool> _applyDesktopWallpaper(String path) async {
  try {
    if (Platform.isLinux) {
      for (final List<String> command in linuxWallpaperCommands(path)) {
        try {
          final ProcessResult result = await Process.run(
            command.first,
            command.sublist(1),
          );
          if (result.exitCode == 0) return true;
        } on Object {
          continue;
        }
      }
      return false;
    }
    if (Platform.isMacOS) {
      final ProcessResult result = await Process.run('osascript', [
        '-e',
        'tell application "Finder" to set desktop picture to '
            'POSIX file "$path"',
      ]);
      return result.exitCode == 0;
    }
    if (Platform.isWindows) {
      final String escaped = path.replaceAll("'", "''");
      final ProcessResult result = await Process.run('powershell', [
        '-NoProfile',
        '-Command',
        "Add-Type -TypeDefinition 'using System.Runtime.InteropServices; "
            'public class W { [DllImport("user32.dll", CharSet=CharSet.Auto)] '
            'public static extern int SystemParametersInfo(int uAction, '
            "int uParam, string lpvParam, int fuWinIni); }'; "
            "[W]::SystemParametersInfo(20, 0, '$escaped', 3)",
      ]);
      return result.exitCode == 0;
    }
  } on Object {
    return false;
  }
  return false;
}

/// §653 FluffyHoofs live wallpaper (Android): GIF/video/
/// still from a local file, muted + loop, paused when the
/// wallpaper is not visible / screen off. Android asks the
/// user to confirm the live wallpaper; home vs lock is the
/// system picker's choice there, not something the app can
/// force. Desktop/iOS have no equivalent in-app service.
/// §668 honest live-wallpaper outcome text: an unsupported
/// video codec shows its poster frame, never silent black.
String liveWallpaperMessage({
  required bool active,
  required bool pickerOpened,
  bool videoSupported = true,
}) {
  if (active && !videoSupported) {
    return 'This video codec is not supported on this '
        'device, so its poster frame is shown instead of '
        'a black wallpaper.';
  }
  if (active) {
    return 'Live wallpaper updated. It stays muted, loops '
        'and pauses when not visible.';
  }
  if (pickerOpened) {
    return 'Confirm FluffyHoofs in the Android wallpaper '
        'picker (home/lock is chosen there), then apply '
        'again to mark it current. It stays muted and '
        'pauses when not visible.';
  }
  return 'Android could not open the live wallpaper picker.';
}

Future<WallpaperResult> setLiveWallpaper({
  required String filePath,
  required String kind,
  String fit = 'cover',
  double blur = 0,
  double dim = 0,
}) async {
  if (!Platform.isAndroid) {
    return WallpaperResult(
      success: false,
      message: Platform.isIOS
          ? wallpaperUnsupportedMessage(TargetPlatform.iOS)
          : 'Animated wallpapers need the Android live '
                'wallpaper service. On desktop, apply a still '
                'image as the background instead.',
    );
  }
  try {
    final Object? raw = await _wallpaperChannel.invokeMethod<Object?>(
      'setLiveWallpaper',
      {
        'filePath': filePath,
        'kind': kind,
        'fit': fit,
        'blur': blur,
        'dim': dim,
      },
    );
    final Map<Object?, Object?> result = raw is Map
        ? raw.cast<Object?, Object?>()
        : const {};
    final bool active = result['active'] == true;
    final bool pickerOpened = result['pickerOpened'] == true;
    return WallpaperResult(
      success: active,
      message: liveWallpaperMessage(
        active: active,
        pickerOpened: pickerOpened,
        videoSupported: result['videoSupported'] != false,
      ),
    );
  } on Object catch (error) {
    return WallpaperResult(
      success: false,
      message: 'Could not set the live wallpaper: $error',
    );
  }
}

/// §653 optional Muzei provider: still images from the
/// active Wallpapers folder are published to Muzei when it
/// asks. Muzei controls order/advance for its own live
/// wallpaper; GIF/video stay in FluffyHoofs' own service.
Future<WallpaperResult> refreshMuzeiProvider() async {
  if (!Platform.isAndroid) {
    return const WallpaperResult(
      success: false,
      message: 'Muzei is Android-only.',
    );
  }
  try {
    final bool ok =
        await _wallpaperChannel.invokeMethod<bool>('refreshMuzei') ?? false;
    return WallpaperResult(
      success: ok,
      message: ok
          ? 'Muzei provider updated with the active folder '
                'still images. Choose FluffyHoofs inside Muzei.'
          : 'Muzei provider could not be updated.',
    );
  } on Object catch (error) {
    return WallpaperResult(
      success: false,
      message: 'Muzei provider could not be updated: $error',
    );
  }
}

/// Menu row shared by Gallery/Creator/Feeds image menus.
PopupMenuItem<String> wallpaperPopupMenuItem({String value = 'wallpaper'}) =>
    PopupMenuItem<String>(
      value: value,
      child: const Row(
        children: [
          Icon(Icons.wallpaper_outlined),
          SizedBox(width: 16),
          Flexible(child: Text('Set as background')),
        ],
      ),
    );

Future<void> showWallpaperResult(
  BuildContext context,
  Future<WallpaperResult> future,
) async {
  final WallpaperResult result = await future;
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      duration: Duration(seconds: result.success ? 3 : 6),
      content: Text(result.message),
    ),
  );
}
