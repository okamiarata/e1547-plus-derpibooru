import 'dart:io';

import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§831 desktop website-session button is not disabled', () {
    final String source = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    expect(source, isNot(contains('onPressed: philomenaDesktopWebView')));
    expect(
      source,
      isNot(contains('Website-session capture needs the phone/tablet')),
    );
    expect(source, contains('streamingWebSessionCapturePage('));
    expect(source, contains('StreamingDesktopWebSessionPage'));
    expect(source, contains('InlineDesktopWebView('));
    // Edit carries Gallery's Sign in / Guest selector.
    expect(source, contains('AuthModeSelector('));
    expect(source, contains('streamingSourceCanSignIn(current)'));
  });

  test('§831 capture secret is the cookie header', () {
    expect(
      streamingCaptureSecret(
        cookies: const {'SESSDATA': 'abc', 'bili_jct': 'xyz'},
        host: 'www.bilibili.com',
      ),
      'SESSDATA=abc; bili_jct=xyz',
    );
  });
}
