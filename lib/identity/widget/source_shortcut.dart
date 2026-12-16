import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/data/client.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// §363 source shortcut: opens the app with this exact
/// Gallery source/account selected.
///
/// Android: pinned shortcut (ShortcutManager) with the
/// source favicon / account avatar and the source name; the
/// launcher decides whether to show its confirmation and may
/// refuse on some launchers — reported honestly.
/// Desktop: a shortcut file (.desktop / .url / .webloc)
/// saved where the user picks, with the source icon saved
/// beside the app data and referenced from the file.
/// Other platforms: the deep link is copied; the OS decides
/// what can pin it.
Uri sourceShortcutUri(Identity identity) => Uri(
  scheme: 'fluffyhoof',
  host: 'source',
  path: '/${identity.id}',
  queryParameters: {'host': identity.host},
);

String sourceShortcutLabel(Identity identity) {
  final String source =
      sourcePresetForHost(identity.host)?.name ??
      customHostGallerySourceForHost(identity.host)?.name ??
      linkToDisplay(identity.host);
  final String? username = identity.username?.trim();
  return username == null || username.isEmpty ? source : '$source · $username';
}

bool isSourceShortcutUri(Uri uri) =>
    uri.scheme == 'fluffyhoof' && uri.host == 'source';

int? sourceShortcutIdentityId(Uri uri) =>
    int.tryParse(uri.pathSegments.isEmpty ? '' : uri.pathSegments.first);

String linuxDesktopShortcut({
  required String label,
  required Uri uri,
  required String executable,
  required String iconPath,
}) =>
    '[Desktop Entry]\n'
    'Type=Application\n'
    'Name=$label\n'
    'Comment=Open $label in ${displayAppName.value}\n'
    'Exec="$executable" "$uri"\n'
    'Icon=$iconPath\n'
    'Terminal=false\n'
    'Categories=Network;\n';

String windowsUrlShortcut({required Uri uri, required String iconPath}) =>
    '[InternetShortcut]\n'
    'URL=$uri\n'
    'IconFile=$iconPath\n'
    'IconIndex=0\n';

String macWeblocShortcut(Uri uri) =>
    '<?xml version="1.0" encoding="UTF-8"?>\n'
    '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" '
    '"http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n'
    '<plist version="1.0"><dict><key>URL</key>'
    '<string>$uri</string></dict></plist>\n';

bool _isRaster(Uint8List bytes) =>
    bytes.length > 8 &&
    ((bytes[0] == 0x89 && bytes[1] == 0x50) || // PNG
        (bytes[0] == 0xFF && bytes[1] == 0xD8) || // JPEG
        (bytes[0] == 0x47 && bytes[1] == 0x49)); // GIF

Future<Uint8List?> _downloadIcon(String url) async {
  try {
    final HttpClient client = HttpClient();
    final HttpClientRequest request = await client.getUrl(Uri.parse(url));
    request.headers.set(HttpHeaders.userAgentHeader, 'FluffyHoofs');
    final HttpClientResponse response = await request.close();
    if (response.statusCode != 200) return null;
    final BytesBuilder builder = BytesBuilder();
    await for (final List<int> chunk in response) {
      builder.add(chunk);
      if (builder.length > 2 * 1024 * 1024) return null;
    }
    final Uint8List bytes = builder.takeBytes();
    return _isRaster(bytes) ? bytes : null;
  } on Object {
    return null;
  }
}

/// Source favicon first (bundled, then the site's), account
/// avatar as the alternative the user asked for.
Future<Uint8List?> sourceShortcutIconBytes(
  Identity identity, {
  String? avatarUrl,
}) async {
  final String? faviconHost = getFaviconHost(identity.host);
  if (faviconHost != null) {
    try {
      final ByteData data = await rootBundle.load(
        'assets/icon/favicons/$faviconHost.png',
      );
      return data.buffer.asUint8List();
    } on Object {
      // Fall through to network candidates.
    }
  }
  final String host = bareCustomHostName(identity.host);
  final List<String> candidates = [
    if (avatarUrl != null && avatarUrl.isNotEmpty) avatarUrl,
    ...?networkFaviconCandidates[host],
    if (jsonGallerySpecForHost(identity.host)?.faviconUrl.isNotEmpty ?? false)
      jsonGallerySpecForHost(identity.host)!.faviconUrl,
    'https://$host/apple-touch-icon.png',
    'https://$host/favicon.png',
  ];
  for (final String url in candidates) {
    final Uint8List? bytes = await _downloadIcon(url);
    if (bytes != null) return bytes;
  }
  try {
    final ByteData data = await rootBundle.load('assets/icon/app/inapp.png');
    return data.buffer.asUint8List();
  } on Object {
    return null;
  }
}

Future<void> createSourceShortcut(
  BuildContext context,
  Identity identity,
) async {
  final String label = sourceShortcutLabel(identity);
  final Uri uri = sourceShortcutUri(identity);
  String? avatarUrl;
  try {
    avatarUrl =
        (await context.read<TraitsClient>().getOrNull(identity.id).stream.first)
            ?.avatar;
  } on Object {
    avatarUrl = null;
  }
  final Uint8List? icon = await sourceShortcutIconBytes(
    identity,
    avatarUrl: avatarUrl,
  );
  if (!context.mounted) return;

  if (Platform.isAndroid) {
    bool ok = false;
    try {
      ok =
          await appearanceChannel.invokeMethod<bool>('requestPinnedShortcut', {
            'id': 'source-${identity.id}',
            'label': label,
            'longLabel': '$label in ${displayAppName.value}',
            'uri': uri.toString(),
            'iconBase64': icon == null ? '' : base64.encode(icon),
          }) ??
          false;
    } on Object {
      ok = false;
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Shortcut requested: confirm it on your home screen.'
              : 'Your launcher does not allow pinned shortcuts here. '
                    'The deep link was copied instead.',
        ),
      ),
    );
    if (!ok) await Clipboard.setData(ClipboardData(text: uri.toString()));
    return;
  }

  if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
    final Directory support = await getApplicationSupportDirectory();
    final Directory dir = Directory(p.join(support.path, 'shortcuts'));
    await dir.create(recursive: true);
    final File iconFile = File(p.join(dir.path, 'source-${identity.id}.png'));
    if (icon != null) await iconFile.writeAsBytes(icon);
    final String safe = label.replaceAll(RegExp(r'[^A-Za-z0-9 _-]+'), '-');
    final (String fileName, String contents) = Platform.isLinux
        ? (
            '$safe.desktop',
            linuxDesktopShortcut(
              label: label,
              uri: uri,
              executable: Platform.resolvedExecutable,
              iconPath: iconFile.path,
            ),
          )
        : Platform.isWindows
        ? ('$safe.url', windowsUrlShortcut(uri: uri, iconPath: iconFile.path))
        : ('$safe.webloc', macWeblocShortcut(uri));
    final String? output = await FilePicker.platform.saveFile(
      dialogTitle: 'Save source shortcut',
      fileName: fileName,
      bytes: Uint8List.fromList(utf8.encode(contents)),
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          output == null
              ? 'Shortcut not saved.'
              : 'Shortcut saved. Put it on your desktop; it opens '
                    '$label in ${displayAppName.value}.',
        ),
      ),
    );
    return;
  }

  await Clipboard.setData(ClipboardData(text: uri.toString()));
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        context.tr('Deep link copied. This platform decides what can pin it.'),
      ),
    ),
  );
}
