import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§398 landscape phone keeps phone rail, not tablet', () {
    const Size landscapePhone = Size(800, 360);
    expect(RouterDrawerRail.isCompactSize(landscapePhone), isTrue);
    expect(RouterDrawerRail.widthForSize(landscapePhone), 48);
    expect(RouterDrawerRail.iconSizeForSize(landscapePhone), 20);
    expect(RouterDrawerRail.expandedIconSizeForSize(landscapePhone), 24);
    expect(RouterDrawerRail.rowHeightForSize(landscapePhone), 44);
    expect(RouterDrawerRail.fullWidthForSize(landscapePhone), 304);
    expect(RouterDrawerRail.fullWidthForSize(const Size(560, 320)), 280);
  });

  test('§398 portrait phone, tablet and desktop unchanged', () {
    expect(RouterDrawerRail.widthForSize(const Size(390, 800)), 48);
    expect(RouterDrawerRail.rowHeightForSize(const Size(390, 800)), 56);
    expect(RouterDrawerRail.widthForSize(const Size(800, 1200)), 72);
    expect(RouterDrawerRail.iconSizeForSize(const Size(800, 1200)), 24);
    expect(RouterDrawerRail.widthForSize(const Size(1280, 800)), 80);
    expect(RouterDrawerRail.iconSizeForSize(const Size(1280, 800)), 26);
  });
}
