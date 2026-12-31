import 'dart:io';

import 'package:e1547/shared/data/philomena.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1254 every fallback form derives from the animated base', () {
    const base = 'animated:true';
    expect(philomenaAnimatedFallbackTags(base, 0), 'mime_type:video/webm');
    expect(philomenaAnimatedFallbackTags(base, 1), 'original_format:gif');
    expect(philomenaAnimatedFallbackTags(base, 2), 'mime_type:video/mp4');
    expect(philomenaAnimatedFallbackTags(base, 3), 'animated');
    // The old recursion fed the form back as tags and stopped.
    expect(philomenaAnimatedFallbackTags('mime_type:video/webm', 1), isNull);
  });
  test('§1254 client carries base and tries forms with filter first', () {
    final src = File('lib/post/data/client.dart').readAsStringSync();
    expect(src, contains('animatedFallbackBaseTags'));
    expect(src, contains('omitFilter: omitFilter'));
    expect(src, contains("'tags': animatedFallbackBaseTags ?? tags"));
  });
}
