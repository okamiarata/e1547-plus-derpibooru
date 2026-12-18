import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §672 Rule34 r34-react grey after Google sign-in
/// (Okami 2026-12-17): only r34-react Preferences, check
/// opaque until the complete pair shows there.
void main() {
  test('capture reads only r34-react, never rule34.xxx', () {
    expect(
      isRule34CapturePageUrl(
        Uri.parse('https://kurozenzen.github.io/r34-react/#/preferences'),
      ),
      isTrue,
    );
    expect(
      isRule34CapturePageUrl(Uri.parse('https://rule34.xxx/index.php')),
      isFalse,
    );
    expect(rule34LoginUrl, rule34ReactPreferencesUrl);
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

  test('check proof needs complete pair on Preferences', () {
    expect(
      rule34CaptureSessionReady(
        pageHtml: '<body>Preferences</body>',
        pageUrl: rule34ReactPreferencesUrl,
      ),
      isFalse,
    );
  });
}
