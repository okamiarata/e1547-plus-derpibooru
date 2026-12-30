import 'dart:io';

import 'package:e1547/identity/widget/desktop_session.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1200 Kurosearch pair visible, Confirm opaque PC', () {
    test('main-frame href wins over a Firebase subframe report', () {
      // The embedded plugin reports every frame (§1109):
      // Kurosearch Account's Firebase auth iframe overwrote
      // the reported URL, the poll judged an external auth
      // page and never probed the pair on screen.
      final String? pageUrl = desktopCapturePageUrl(
        reportedUrl: 'https://example.firebaseapp.com/__/auth/iframe',
        locationHref: rule34KurosearchAccountUrl,
      );
      expect(pageUrl, rule34KurosearchAccountUrl);
      expect(
        captureExternalAuthHost('kurosearch.com', Uri.parse(pageUrl!)),
        isFalse,
      );
      expect(
        rule34CaptureSessionReady(
          pageHtml:
              'API Key\n'
              'Use your own API key to rule34.xxx.\n'
              'User Id: 123456\n'
              'API Key:abcdef1234567890\n'
              'Supertags',
          pageUrl: pageUrl,
        ),
        isTrue,
      );
    });

    test('reported URL is only the fallback', () {
      expect(
        desktopCapturePageUrl(
          reportedUrl: rule34KurosearchAccountUrl,
          locationHref: null,
        ),
        rule34KurosearchAccountUrl,
      );
      expect(
        desktopCapturePageUrl(
          reportedUrl: rule34KurosearchAccountUrl,
          locationHref: 'about:blank',
        ),
        rule34KurosearchAccountUrl,
      );
      // A real main-frame auth round-trip still reads as
      // external: Google sign-in is never probed.
      final String? google = desktopCapturePageUrl(
        reportedUrl: rule34KurosearchAccountUrl,
        locationHref: 'https://accounts.google.com/signin',
      );
      expect(
        captureExternalAuthHost('kurosearch.com', Uri.parse(google!)),
        isTrue,
      );
    });

    test('poll reads location.href and probes with that URL', () {
      final String source = File(
        'lib/identity/widget/desktop_session.dart',
      ).readAsStringSync();
      expect(source, contains('desktopCapturePageUrl('));
      expect(source, contains("evaluateJavaScript('location.href')"));
      expect(source, contains('_readPageHtml(webview, pageUrl: pageUrl)'));
    });
  });
}
