import 'dart:io';

import 'package:e1547/shared/data/wallpaper.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// §667 no iOS/iPhone info in visible UI strings.
void main() {
  test('wallpaper unsupported message does not mention iOS', () {
    for (final TargetPlatform platform in TargetPlatform.values) {
      final String message = wallpaperUnsupportedMessage(platform);
      expect(message, isNot(contains('iOS')));
      expect(message, isNot(contains('iPhone')));
    }
  });

  test('visible UI literals do not mention iOS/iPhone', () {
    final RegExp literal = RegExp(r"'[^'\n]*(iOS|iPhone)[^'\n]*'");
    final List<String> offenders = [];
    for (final FileSystemEntity entity in Directory(
      'lib',
    ).listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      // BOOTH product category and internal UA are not platform info.
      if (entity.path.endsWith('post/data/booth.dart') ||
          entity.path.endsWith('shared/data/media_headers.dart')) {
        continue;
      }
      for (final RegExpMatch match in literal.allMatches(
        entity.readAsStringSync(),
      )) {
        offenders.add('${entity.path}: ${match.group(0)}');
      }
    }
    expect(offenders, isEmpty);
  });

  test('Muzei recommended links are exact', () {
    expect(muzeiLinks, [
      ('GitHub', 'https://github.com/muzei/muzei'),
      (
        'Google Play',
        'https://play.google.com/store/apps/details?id=net.nurik.roman.muzei',
      ),
      ('F-Droid', 'https://f-droid.org/packages/net.nurik.roman.muzei/'),
    ]);
  });
}
