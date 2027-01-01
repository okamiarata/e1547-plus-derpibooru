import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1365 hidden WebView mounts for every mobile source', () {
    final String host = File(
      'lib/post/widget/philomena_webview.dart',
    ).readAsStringSync();
    // Tumblr in Gallery was in neither the hand-kept
    // host list nor the mounted drawer modes, so the
    // Android runner threw failed-unsupported instantly.
    expect(host, contains('Offstage(child: PhilomenaWebView(host: host))'));
    expect(host, isNot(contains('final bool sourceHost')));
    expect(host, isNot(contains('DrawerMode.manga')));
    // Desktop still returns the child alone.
    expect(
      host,
      contains(
        'if (!philomenaWebViewSupported || philomenaDesktopWebView) '
        'return child;',
      ),
    );
  });
}
