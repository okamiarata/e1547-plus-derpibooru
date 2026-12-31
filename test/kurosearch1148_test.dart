import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1148 Kurosearch PC covers + Confirm', () {
    test('rule34 media carries kurosearch Referer, no browser UA (§1233)', () {
      for (final String url in [
        'https://wimg.rule34.xxx/thumbnails/1/thumbnail_a.jpg',
        'https://us.rule34.xxx/images/1/a.jpg',
        'https://api-cdn.rule34.xxx/samples/1/sample_a.jpg',
      ]) {
        final Map<String, String>? headers = mediaHttpHeaders(url);
        expect(headers?['Referer'], 'https://kurosearch.com/', reason: url);
        expect(headers?.containsKey('User-Agent'), isFalse, reason: url);
        expect(headers?.keys, isNot(contains('Cookie')), reason: url);
      }
      expect(mediaHttpHeaders('https://example.com/a.jpg'), isNull);
    });

    test('labelled pair on Account page lights Confirm', () {
      const String page = '<section><h2>API key</h2>'
          '<p>User ID: 123456</p>'
          '<p>API key: abcdef1234567890</p></section>';
      expect(
        rule34CaptureSessionReady(
          pageHtml: page,
          pageUrl: rule34KurosearchAccountUrl,
        ),
        isTrue,
      );
      // Guest Account page: no pair, never lights.
      expect(
        rule34CaptureSessionReady(
          pageHtml: '<section><h2>API key</h2><p>Sign in</p></section>',
          pageUrl: rule34KurosearchAccountUrl,
        ),
        isFalse,
      );
      // Another site's page never proves, pair or not.
      expect(
        rule34CaptureSessionReady(
          pageHtml: page,
          pageUrl: 'https://rule34.xxx/account',
        ),
        isFalse,
      );
    });

    test('probe carries section heading, guards passwords', () {
      expect(rule34CaptureProbeScript, contains('section,form,fieldset'));
      expect(rule34CaptureProbeScript, contains("e.type === 'password'"));
    });
  });
}
