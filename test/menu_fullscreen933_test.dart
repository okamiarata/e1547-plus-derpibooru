import 'dart:io';

import 'package:e1547/shared/data/nsfw_switch.dart';
import 'package:e1547/shared/widget/navigation.dart';
import 'package:flutter_test/flutter_test.dart';

/// §933 (Okami 2026-12-23 10:34 CST: «Y sigue pasando
/// lo de que si hay pantalla completa en la app
/// desaparece el menu colapsado»): third report after
/// §880/§910. The immersive hold hid the collapsed
/// rail, so any exit path that missed a release —
/// covered route, hidden workspace tab, split panel,
/// stale hold — stranded the app menu-less. The rail
/// now stays present in and after fullscreen; the
/// hold only drives the immersive playback bar.
void main() {
  setUp(() {
    resetFullscreenMenuHidden();
    drawerCollapsedSwitch.value = true;
    drawerExpandedSwitch.value = false;
  });

  test('§933 hold never activates a duplicate safety ☰', () {
    final FullscreenMenuHide hold = FullscreenMenuHide()..set(true);
    expect(fullscreenMenuHiddenCount.value, 1);
    // Rail carries the only hamburger, fullscreen or not.
    expect(fullscreenMenuSafetyActive, isFalse);
    hold.release();
    expect(fullscreenMenuHiddenCount.value, 0);
    expect(fullscreenMenuSafetyActive, isFalse);
  });

  test('§933 rail layout ignores the immersive hold', () {
    final String navigation = File(
      'lib/shared/widget/navigation.dart',
    ).readAsStringSync();
    expect(
      navigation,
      contains('final bool collapsed = drawerCollapsedSwitch.value;'),
    );
    expect(
      navigation,
      isNot(
        contains(
          'drawerCollapsedSwitch.value && '
          'fullscreenMenuHiddenCount.value == 0',
        ),
      ),
    );
    final String appbar = File(
      'lib/shared/widget/appbar.dart',
    ).readAsStringSync();
    expect(appbar, contains('§933 supersedes §799'));
    expect(appbar, isNot(contains('menuHiddenByFullscreen')));
    // The hold still hides the playback bar immersive
    // (§603) — only the menu is decoupled.
    final String playlist = File(
      'lib/studio/widget/playlist.dart',
    ).readAsStringSync();
    expect(playlist, contains('if (fullscreenHidden > 0)'));
  });
}
