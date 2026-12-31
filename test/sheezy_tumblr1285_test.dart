import 'dart:io';

import 'package:e1547/post/data/custom_hosts.dart';
import 'package:e1547/post/data/tumblr.dart';
import 'package:e1547/shared/data/website_document.dart';
import 'package:flutter_test/flutter_test.dart';

// §1285 (Okami 2026-12-31 10:31 CST, PC build
// §1266–§1275: «sheezy art y tumblr aun no
// cargan», tras §1236/§1237): both hidden legs
// seeded the whole stored jar, Cloudflare
// transport cookies included — §1278 proved a
// stored cf_clearance answers a fresh bot check
// in the hidden window. Tumblr also missed a
// JSON-escaped csrfToken in dashboard state.
void main() {
  tearDown(() {
    websitePageScriptRunner = null;
    websiteDocumentReader = null;
  });

  test('§1285 seed strips transport, keeps session', () {
    final seed = hiddenSeedCookiesWithoutTransport(const {
      'cookie': 'cf_clearance=old; __cf_bm=old; pfp=sess; other=1',
    });
    expect(seed, {'pfp': 'sess', 'other': '1'});
    expect(
      hiddenSeedCookiesWithoutTransport(const {
        'cookie': 'cf_clearance=only',
      }),
      isEmpty,
    );
  });

  test('§1285 sheezy hidden seeds without transport', () async {
    Map<String, String>? seeded;
    websitePageScriptRunner =
        ({
          required String pageUrl,
          required String script,
          bool waitForLoad = false,
          Map<String, String> seedCookies = const {},
          Map<String, String> seedWebStorage = const {},
        }) async {
          seeded = seedCookies;
          return 'html:<a href="/user/gallery/slug">x</a>';
        };
    final html = await sheezyHiddenDocument(
      'https://sheezy.art/browse?q=%3Edate',
      identityHeaders: const {'cookie': 'cf_clearance=old; sess=1'},
    );
    expect(html, contains('/gallery/'));
    expect(seeded, {'sess': '1'});
    expect(sheezyHiddenReadScript, contains('just a moment'));
  });

  test('§1285 tumblr csrf escaped + cookie strip', () {
    expect(
      tumblrCsrfTokenFromHtml(r'{\"csrfToken\":\"tok123\"}'),
      'tok123',
    );
    expect(
      tumblrCsrfTokenFromHtml('{"csrfToken":"plain"}'),
      'plain',
    );
    expect(
      tumblrSessionCookie(const {
        'cookie': 'cf_clearance=old; pfp=sess',
      }),
      'pfp=sess',
    );
    expect(
      tumblrFeedHiddenScript('https://www.tumblr.com/api/v2/x'),
      contains(r'\"csrfToken\"'),
    );
    final src = File('lib/post/data/client.dart').readAsStringSync();
    final i = src.indexOf('§1285: transport cookies stripped');
    expect(i, greaterThan(0));
    expect(
      src.substring(i, i + 300),
      contains('hiddenSeedCookiesWithoutTransport'),
    );
  });
}
