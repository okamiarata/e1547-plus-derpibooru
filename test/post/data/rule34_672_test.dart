import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §672 Rule34 r34-react grey after Google sign-in
/// (Okami 2026-12-17): only Kurosearch Account, check
/// opaque until the complete pair shows there.
void main() {
  test('capture reads only Kurosearch, never demo or rule34.xxx', () {
    expect(
      isRule34CapturePageUrl(Uri.parse('https://kurosearch.com/account')),
      isTrue,
    );
    expect(
      isRule34CapturePageUrl(Uri.parse('https://rule34.xxx/index.php')),
      isFalse,
    );
    // §686: the old r34-react demo is no longer read.
    expect(
      isRule34CapturePageUrl(
        Uri.parse('https://kurozenzen.github.io/r34-react/#/preferences'),
      ),
      isFalse,
    );
    expect(rule34LoginUrl, rule34KurosearchAccountUrl);
  });

  test('firebase auth handler is transient grey, google is not', () {
    expect(
      isRule34AuthHandlerUrl(
        Uri.parse('https://example.firebaseapp.com/__/auth/handler'),
      ),
      isTrue,
    );
    expect(
      isRule34AuthHandlerUrl(Uri.parse('https://accounts.google.com/signin')),
      isFalse,
    );
  });

  test('check proof needs complete pair on Account', () {
    expect(
      rule34CaptureSessionReady(
        pageHtml: '<body>Account</body>',
        pageUrl: rule34KurosearchAccountUrl,
      ),
      isFalse,
    );
  });
}
