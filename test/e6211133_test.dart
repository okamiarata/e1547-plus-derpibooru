import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final String image = File(
    'lib/post/widget/shared/image.dart',
  ).readAsStringSync();

  test('§1133 e926 first failure goes straight to mirror', () {
    // Okami 2026-12-28 11:18 CST, PC e926 grid all
    // hexagon: «E621 sigue fallando a veces». §1110 made
    // the mirror first fallback but behind 3 same-URL
    // retries against the challenged CDN.
    final int mirrorGate = image.indexOf('if (_isE926StaticUrl(url)) {');
    final int maxRetries = image.indexOf('if (_attempt >= _maxRetries) {');
    expect(mirrorGate, greaterThan(-1));
    expect(maxRetries, greaterThan(mirrorGate));
    expect(image, contains("'outcome': 'mirror-fallback',"));
    // Shorter hang timeout on the challenged host.
    expect(image, contains('e926Static ? 6 : 15'));
  });

  test('§1133 e621 family retries spread by URL hash', () {
    expect(image, contains('_isE621FamilyStaticUrl(url)'));
    expect(
      image,
      contains('1500 * (_attempt + 1) + (url.hashCode.abs() % 1500)'),
    );
    // Mirror stays same-tier first fallback (§1110) and
    // the post itself stays e926.
    final int mirror = image.indexOf(
      '..._e926MirrorUrls(widget.post, widget.size),',
    );
    final int tiers = image.indexOf('...switch (widget.size) {');
    expect(mirror, greaterThan(-1));
    expect(tiers, greaterThan(mirror));
  });
}
