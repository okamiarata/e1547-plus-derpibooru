import 'package:e1547/shared/data/media_headers.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §526 Fluffle/FuzzySearch results open in the Gallery
/// viewer of their exact source account, never the embedded
/// browser; Inkbunny/e621 fetch through that account so the
/// image loads.
void main() {
  test('FA/Weasyl/Inkbunny/e621 results parse as Gallery posts', () {
    final cases = <String, (String, String, int)>{
      'https://www.furaffinity.net/view/123/': (
        'furaffinity.net',
        'furaffinity',
        123,
      ),
      'https://www.weasyl.com/submission/456': ('weasyl.com', 'weasyl', 456),
      'https://inkbunny.net/s/789': ('inkbunny.net', 'inkbunny', 789),
      'https://e621.net/posts/1011': ('e621.net', 'e621', 1011),
    };
    for (final entry in cases.entries) {
      final parsed = parseCharacterPublicationLink(entry.key);
      expect(parsed, isNotNull, reason: entry.key);
      expect((parsed!.host, parsed.kind, parsed.id), entry.value);
    }
  });

  test('e621/e926/Inkbunny CDN gets referer and browser UA', () {
    for (final (url, referer) in [
      (
        'https://static1.e621.net/data/preview/ab/cd/x.jpg',
        'https://e621.net/',
      ),
      (
        'https://static1.e926.net/data/sample/ab/cd/x.webp',
        'https://e926.net/',
      ),
      (
        'https://static2.e926.net/data/preview/ab/cd/x.jpg',
        'https://e926.net/',
      ),
    ]) {
      final headers = mediaHttpHeaders(url);
      expect(headers?['Referer'], referer, reason: url);
      expect(headers?['User-Agent'], contains('Mozilla'), reason: url);
      expect(headers?['User-Agent'], isNot(contains('Android')), reason: url);
    }
  });

  test('known-source failure is honest, never browser fallback', () {
    expect(
      inlinePublicationFailureMessage(
        'https://www.furaffinity.net/view/123/',
        const PublicationLinkFailed('Sign in first.'),
      ),
      'Sign in first.',
    );
    expect(
      inlinePublicationFailureMessage(
        'https://www.weasyl.com/submission/456',
        const PublicationLinkUnsupported(),
      ),
      contains('www.weasyl.com'),
    );
  });
}
