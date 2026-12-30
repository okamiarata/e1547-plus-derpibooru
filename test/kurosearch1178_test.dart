import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1178 Kurosearch pair on screen lights Confirm PC', () {
    test('span-wrapped labelled pair in outerHTML parses', () {
      // Account renders each value in its own span: a tag
      // sits between label and value in outerHTML.
      const String page =
          '<section><h2>API Key</h2> '
          '<div>User Id:<span class="pair">123456</span></div> '
          '<div>API Key:<span class="pair">abcdef1234567890</span></div> '
          '</section>';
      expect(
        rule34CaptureSessionReady(
          pageHtml: page,
          pageUrl: rule34KurosearchAccountUrl,
        ),
        isTrue,
      );
    });

    test('rendered visible text pair parses, no fallback banner', () {
      const String page =
          'API Key\n'
          'Use your own API key to rule34.xxx.\n'
          'User Id:123456\n'
          'API Key:abcdef1234567890\n'
          'How to get an API key? Check here.';
      expect(
        rule34CaptureSessionReady(
          pageHtml: page,
          pageUrl: rule34KurosearchAccountUrl,
        ),
        isTrue,
      );
      expect(
        rule34CaptureNeedsFallback(
          pageHtml: page,
          pageUrl: rule34KurosearchAccountUrl,
        ),
        isFalse,
      );
    });

    test('probe leads with visible text, guards passwords', () {
      expect(rule34CaptureProbeScript, contains('document.body.innerText'));
      expect(
        rule34CaptureProbeScript,
        isNot(contains('document.documentElement.outerHTML')),
      );
      expect(rule34CaptureProbeScript, contains("e.type === 'password'"));
    });

    test('guest page and other hosts never light', () {
      expect(
        rule34CaptureSessionReady(
          pageHtml: 'API Key\nSign in to save your pair.',
          pageUrl: rule34KurosearchAccountUrl,
        ),
        isFalse,
      );
      expect(
        rule34CaptureSessionReady(
          pageHtml: 'User Id:123456\nAPI Key:abcdef1234567890',
          pageUrl: 'https://rule34.xxx/account',
        ),
        isFalse,
      );
    });
  });
}
