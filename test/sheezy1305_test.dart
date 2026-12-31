import 'package:e1547/post/data/custom_hosts.dart';
import 'package:e1547/shared/data/website_document.dart';
import 'package:flutter_test/flutter_test.dart';

// §1305 (Okami 2026-12-31 13:29 CST, PC build
// §1286–§1299: «Y sheezy art aun no carga»): §1285
// stripped transport cookies with no retry — the
// Tumblr §1286 twin named unswept at the repaso.
void main() {
  tearDown(() {
    websitePageScriptRunner = null;
    websiteDocumentReader = null;
  });

  test('§1305 attempts stripped then full jar', () {
    final attempts = sheezyHiddenSeedAttempts(const {
      'cookie': 'cf_clearance=old; __cf_bm=old; sess=1',
    });
    expect(attempts.length, 2);
    expect(attempts.first, {'sess': '1'});
    expect(attempts.last['cf_clearance'], 'old');
    expect(sheezyHiddenSeedAttempts(const {'cookie': 'sess=1'}).length, 1);
    expect(sheezyHiddenSeedAttempts(null).single, isEmpty);
  });

  test('§1305 stripped wall retries full jar', () async {
    final List<Map<String, String>> seeded = [];
    websitePageScriptRunner =
        ({
          required String pageUrl,
          required String script,
          bool waitForLoad = false,
          Map<String, String> seedCookies = const {},
          Map<String, String> seedWebStorage = const {},
        }) async {
          seeded.add(seedCookies);
          return seedCookies.containsKey('cf_clearance')
              ? 'html:<a href="/user/gallery/slug">x</a>'
              : 'html:<div>Just a moment</div>';
        };
    final html = await sheezyHiddenDocument(
      'https://sheezy.art/browse?q=%3Edate',
      identityHeaders: const {'cookie': 'cf_clearance=old; sess=1'},
    );
    expect(html, contains('/gallery/'));
    expect(seeded.length, 2);
    expect(seeded.first, {'sess': '1'});
    expect(seeded.last['cf_clearance'], 'old');
  });

  test('§1305 stripped success never retries', () async {
    int calls = 0;
    websitePageScriptRunner =
        ({
          required String pageUrl,
          required String script,
          bool waitForLoad = false,
          Map<String, String> seedCookies = const {},
          Map<String, String> seedWebStorage = const {},
        }) async {
          calls++;
          return 'html:<a href="/user/gallery/slug">x</a>';
        };
    expect(
      await sheezyHiddenDocument(
        'https://sheezy.art/browse',
        identityHeaders: const {'cookie': 'cf_clearance=old; sess=1'},
      ),
      contains('/gallery/'),
    );
    expect(calls, 1);
  });
}
