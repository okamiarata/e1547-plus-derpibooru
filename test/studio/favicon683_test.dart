import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/widget/avatar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // §683 (Okami 2026-12-18 tablet): a Streaming source
  // saved with an empty baseUrl crashed its sources-sheet
  // tile with RangeError (length): valid value range is
  // empty: 0 — Uri.tryParse('').host is '' (not null), so
  // SiteFavicon's networkFallback branch indexed an empty
  // candidate list. The shared widget serves
  // Streaming/Music/Video/Radio/Podcast/Gallery alike.
  testWidgets('§683 empty-url favicon paints placeholder, no RangeError', (
    tester,
  ) async {
    // §690: 'latest' is AnimeAV1's prefilled term.
    for (final String url in ['', '   ', 'not a url', 'https://', 'latest']) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SiteFavicon(url: url, size: 32, networkFallback: true),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'url: "$url"');
      expect(find.byType(EaredAvatarPlaceholder), findsOneWidget);
    }
  });

  test('§683 empty url has no favicon candidates', () {
    expect(siteFaviconCandidates(''), isEmpty);
    expect(siteFaviconCandidates('   '), isEmpty);
    expect(siteFaviconCandidates('latest'), isEmpty);
  });
}
