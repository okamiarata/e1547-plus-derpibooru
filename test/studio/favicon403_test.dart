import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§403 favicon candidates go beyond /favicon.ico', () {
    expect(siteFaviconCandidates('https://example.com/some/page'), [
      'https://example.com/favicon.ico',
      'https://example.com/favicon.png',
      'https://example.com/apple-touch-icon.png',
      'https://example.com/apple-touch-icon-precomposed.png',
    ]);
    // Known network hosts keep their real icon first, deduped.
    expect(
      siteFaviconCandidates('https://en.wikifur.com/wiki/Main_Page').first,
      'https://en.wikifur.com/favicon.png',
    );
    expect(siteFaviconCandidates('furaffinity://feed'), isEmpty);
    expect(siteFaviconCandidates('not a url'), isEmpty);
  });

  testWidgets('§403 unreachable favicon ends in fallback glyph', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SiteLinkFavicon(url: 'https://example.invalid/page'),
        ),
      ),
    );
    for (int i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byIcon(Icons.link), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
