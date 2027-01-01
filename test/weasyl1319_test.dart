import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1319 (Okami 2026-12-31 18:07 CST, PC build
/// §1300–§1309 log): Weasyl Dio home 403, hidden
/// unusable 403 seeded=1 storage=0, runner
/// failed-timeout 30 s twice; SessionDetect ready
/// pageProof=true. Stripped-only seeding (§1290)
/// never retried with the full jar — §1286 twin.
void main() {
  group('§1319 Weasyl/Sheezy 403/timeout PC', () {
    test('attempts: stripped first, full jar once', () {
      final List<Map<String, String>> attempts = weasylHiddenSeedAttempts(
        const {'cookie': 'WZL=abc; cf_clearance=xyz; __cf_bm=q'},
      );
      expect(attempts, hasLength(2));
      expect(attempts[0].keys, isNot(contains('cf_clearance')));
      expect(attempts[0].keys, isNot(contains('__cf_bm')));
      expect(attempts[1].keys, contains('cf_clearance'));
      // No transport in jar: single attempt, no retry.
      expect(
        weasylHiddenSeedAttempts(const {'cookie': 'WZL=abc'}),
        hasLength(1),
      );
    });

    test('hidden wall on stripped, full jar answers', () async {
      final List<Map<String, String>> seeds = [];
      websiteDocumentReader =
          ({
            required String host,
            required String url,
            Map<String, String> seedCookies = const {},
            Map<String, String> seedWebStorage = const {},
          }) async {
            seeds.add(seedCookies);
            if (!seedCookies.containsKey('cf_clearance')) {
              return '<html>Just a moment...</html>';
            }
            return '<html><a href="/~artist/submissions/42">x</a></html>';
          };
      addTearDown(() => websiteDocumentReader = null);
      final String? doc = await weasylHiddenDocument(
        'https://www.weasyl.com/search?find=submit',
        identityHeaders: const {'cookie': 'WZL=abc; cf_clearance=xyz'},
      );
      expect(doc, contains('/submissions/42'));
      expect(seeds, hasLength(2));
      expect(seeds[0].keys, isNot(contains('cf_clearance')));
      expect(seeds[1].keys, contains('cf_clearance'));
    });

    test('source: caller cap covers readiness, Dio legs bounded', () {
      final String src = File('lib/post/data/weasyl.dart').readAsStringSync();
      expect(weasylHiddenTimeout, const Duration(seconds: 50));
      expect(src.contains('weasylHiddenSeedAttempts'), isTrue);
      // Favorites §1290 + Hot + Home Dio legs bounded.
      expect(
        'sendTimeout: const Duration(seconds: 15)'.allMatches(src).length,
        greaterThanOrEqualTo(3),
      );
    });
  });
}
