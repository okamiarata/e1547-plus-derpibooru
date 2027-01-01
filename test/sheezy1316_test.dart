import 'package:e1547/post/data/custom_hosts.dart';
import 'package:e1547/shared/data/website_document.dart';
import 'package:flutter_test/flutter_test.dart';

// §1316 (Okami 2026-12-31 15:30 CST, PC build
// §1300–§1309 log: Dio empty cards=0, hidden
// unusable attempt=0 seeded=1 storage=1 exactly
// 45 s later): caller caps 25+20 abandoned both
// desktop legs in the serial queue (§1306 class).
void main() {
  tearDown(() {
    websitePageScriptRunner = null;
    websiteDocumentReader = null;
  });

  test('§1316 caps cover readiness plus script', () {
    // Readiness polls ~30 s; read script waits 15 s;
    // reader challenge poll 12 s.
    expect(sheezyHiddenRunnerTimeout.inSeconds, greaterThanOrEqualTo(50));
    expect(sheezyHiddenReaderTimeout.inSeconds, greaterThanOrEqualTo(45));
  });

  test('§1316 unusable reason names the page', () {
    expect(sheezyHtmlUnusableReason(''), 'empty');
    expect(sheezyHtmlUnusableReason('<div>Just a moment</div>'), 'wall');
    expect(
      sheezyHtmlUnusableReason('<h1>Sign in to Sheezy</h1>'),
      'login',
    );
    expect(sheezyHtmlUnusableReason('<div id="root"></div>'), 'shell');
    expect(
      sheezyHtmlUnusableReason('<a href="/user/gallery/x">x</a>'),
      'usable',
    );
  });

  test('§1316 no transport cookie means one attempt', () async {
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
          expect(seedCookies, {'sess': '1'});
          expect(seedWebStorage.length, 1);
          return 'html:<div id="root"></div>';
        };
    websiteDocumentReader =
        ({
          required String host,
          required String url,
          Map<String, String> seedCookies = const {},
          Map<String, String> seedWebStorage = const {},
        }) async => '<div id="root"></div>';
    expect(
      await sheezyHiddenDocument(
        'https://sheezy.art/browse',
        identityHeaders: const {
          'cookie': 'sess=1',
          'x-fluffyhoof-web-storage-session': '{"token":"v"}',
        },
      ),
      isNull,
    );
    expect(calls, 1);
  });
}
