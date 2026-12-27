import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1092 Linux never loads the WPE inline plugin', () {
    final String surface = File(
      'lib/shared/widget/inline_desktop_webview.dart',
    ).readAsStringSync();
    // Linux branch is the WebKitGTK window fallback; the inline
    // surface only builds off Linux.
    expect(surface, contains('inlineDesktopWebViewSupported'));
    expect(surface, contains('Platform.isLinux'));
    expect(surface, contains('WebviewWindow.create'));
    expect(surface, contains('getAllCookies'));
    expect(
      surface.indexOf('if (Platform.isLinux)'),
      lessThan(surface.indexOf('return inline.InAppWebView(')),
    );

    // The drop script strips telosnex from both generated Linux
    // plugin files, so the plugin is neither compiled nor linked
    // into the binary. (Asserted on the script, not the generated
    // files: `flutter pub get` — including the one `flutter test`
    // just ran — regenerates them with the plugin back in, which
    // is exactly why CI runs the script after pub get.)
    final String drop = File(
      'tool/linux_drop_wpe_plugin.sh',
    ).readAsStringSync();
    expect(drop, contains('generated_plugin_registrant.cc'));
    expect(drop, contains('generated_plugins.cmake'));
    expect(drop, contains('telosnex_inappwebview_linux'));

    // CI re-applies the exclusion after every pub get (which
    // regenerates those files) and smoke-tests that no WPE
    // library ships in the AppImage.
    for (final String path in [
      '.github/workflows/philomena-desktop.yml',
      '.github/workflows/philomena-release.yml',
    ]) {
      final String workflow = File(path).readAsStringSync();
      expect(workflow, contains('linux_drop_wpe_plugin.sh'), reason: path);
      expect(workflow, contains('libWPE'), reason: path);
      expect(
        workflow,
        isNot(contains('test -e squashfs-root/usr/lib/libjpeg.so.8')),
        reason: path,
      );
    }
    expect(File('tool/linux_drop_wpe_plugin.sh').existsSync(), isTrue);
  });
}
