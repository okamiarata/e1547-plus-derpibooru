import 'package:e1547/shared/data/l10n.dart';
import 'dart:io';
import 'dart:typed_data';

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
        'iOS does not let apps set the wallpaper. Export or '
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

Future<WallpaperResult> setBackgroundFromFile(String path) async {
  try {
    final Uint8List bytes = await File(path).readAsBytes();
    return await setBackgroundFromBytes(
      bytes,
      filename: path.split(Platform.pathSeparator).last,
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
}) async {
  if (Platform.isAndroid) {
    try {
      final bool ok =
          await _wallpaperChannel.invokeMethod<bool>('setWallpaper', bytes) ??
          false;
      return WallpaperResult(
        success: ok,
        message: ok
            ? 'Background set (home and lock screen).'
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
  final String safe = filename.replaceAll(RegExp(r'[^\w.\-]+'), '_');
  final File file = File('${dir.path}${Platform.pathSeparator}$safe');
  try {
    await dir.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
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
