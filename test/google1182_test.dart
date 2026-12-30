import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1182 Linux WebKitGTK cookies persist across host processes', () {
    final String core = File(
      'third_party/webkit_webview/linux/webview_core.cc',
    ).readAsStringSync();
    expect(core, contains('webkit_cookie_manager_set_persistent_storage'));
    expect(core, contains('WEBKIT_COOKIE_PERSISTENT_STORAGE_SQLITE'));
    expect(core, contains('cookies.sqlite'));
    expect(core, contains('WEBKIT_COOKIE_POLICY_ACCEPT_ALWAYS'));
  });

  test('§1182 Windows inline uses shared persistent WebView2 profile', () {
    final String dart = File(
      'lib/shared/widget/inline_desktop_webview.dart',
    ).readAsStringSync();
    expect(dart, contains('WebViewEnvironment.create'));
    expect(dart, contains('philomenaDesktopWebView2UserDataFolder()'));
    expect(dart, contains('webViewEnvironment: _environment'));
    expect(dart, contains('incognito: false'));
  });
}
