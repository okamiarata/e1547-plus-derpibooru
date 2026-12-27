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

  test('§1093 Linux bundle carries no Ubuntu shadow libraries', () {
    // §1088's runtime closure copied Ubuntu sonames (icu, jpeg…)
    // into the bundle with RUNPATH; host WebKitGTK/JSC then loaded
    // Ubuntu copies beside Fedora builds and died with the same
    // pas panic even after §1092 dropped WPE. The packaging that
    // worked before §1074 (run 51913561094) had no closure.
    expect(File('tool/linux_bundle_runtime_deps.sh').existsSync(), isFalse);
    for (final String path in [
      '.github/workflows/philomena-desktop.yml',
      '.github/workflows/philomena-release.yml',
    ]) {
      final String workflow = File(path).readAsStringSync();
      expect(workflow, isNot(contains('linux_bundle_runtime_deps')),
          reason: path);
      expect(workflow, contains('libjavascriptcore'), reason: path);
      expect(workflow, contains('libicu'), reason: path);
    }
  });

  test('§1094 Linux embedded sign-in spike with §1093 fallback', () {
    final String surface = File(
      'lib/shared/widget/inline_desktop_webview.dart',
    ).readAsStringSync();
    // Embedded on the system WebKitGTK first; the §1093 window
    // remains the fallback when embedding is unavailable or the
    // host process fails to start.
    expect(surface, contains('WebkitWaylandController.create'));
    expect(surface, contains('isEmbeddingAvailable'));
    expect(surface, contains('_openFallbackWindow'));
    expect(surface, contains('WebkitWaylandView'));
    // Vendored because upstream needs Dart ^3.14.2; the fork
    // builds Dart 3.13, so the vendored constraints must fit.
    final String pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('third_party/webkit_webview_wayland_view'));
    for (final String path in [
      'third_party/webkit_webview_wayland_view/pubspec.yaml',
      'third_party/wayland_native_view/pubspec.yaml',
    ]) {
      final String vendored = File(path).readAsStringSync();
      expect(vendored, contains('sdk: ^3.13.0'), reason: path);
      expect(vendored, isNot(contains('3.14.2')), reason: path);
    }
    // CI installs the compositor build deps and the smoke test
    // still rejects WPE/shadow libraries while allowing our
    // WebKitGTK plugin library.
    for (final String path in [
      '.github/workflows/philomena-desktop.yml',
      '.github/workflows/philomena-release.yml',
    ]) {
      final String workflow = File(path).readAsStringSync();
      expect(workflow, contains('libxkbcommon-dev'), reason: path);
      expect(workflow, contains('libwebkit_webview_plugin'), reason: path);
      expect(workflow, contains('libwebkit2gtk'), reason: path);
    }
  });

  test('§1095 Linux sign-in opens embedded first, window only fallback', () {
    final String surface = File(
      'lib/shared/widget/inline_desktop_webview.dart',
    ).readAsStringSync();
    // §1094 shipped the plumbing but initState opened the
    // external window unconditionally: no embedded page, and
    // the Confirm bar hidden behind that window.
    expect(surface, contains('unawaited(_openLinux())'));
    expect(surface, isNot(contains('if (Platform.isLinux) unawaited(_openFallbackWindow())')));
    expect(
      surface.indexOf('WebkitWaylandController.create'),
      lessThan(surface.indexOf('Future<void> _openFallbackWindow')),
    );
    expect(surface, contains('embedded.launch(widget.initialUrl)'));
    expect(surface, contains('Confirm session button is below'));
  });

  test('§1109 refused subframe navigation never blanks sign-in', () {
    final String surface = File(
      'lib/shared/widget/inline_desktop_webview.dart',
    ).readAsStringSync();
    // Okami 2026-12-27 02:33 CST: embedded nhentai sign-in
    // went white after logging in, Confirm never lit. The
    // plugin reports every frame; stop()+relaunch on a
    // refused ad/captcha iframe looped the main load blank.
    expect(surface, isNot(contains('embedded.stop()')));
    expect(surface, contains('_verifyRefusedNavigation'));
    expect(surface, contains("'location.href'"));
    expect(surface, contains('outcome=subframe-ignored'));
    expect(surface, contains('outcome=hijack-recovered'));
    // A real main-frame hijack still returns to the last
    // allowed page; the guard itself is untouched.
    expect(surface, contains('embedded.launch(lastAllowed())'));
    expect(surface, contains('widget.shouldAllowNavigation(current)'));
  });
}
