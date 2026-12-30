import 'package:e1547/post/data/custom_hosts.dart';
import 'package:e1547/shared/data/website_document.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1207 SPA shell without cards is not usable', () {
    expect(
      sheezyHtmlUsable(
        '<html><head><title>Sheezy.Art</title></head>'
        '<body><div id="root"></div>'
        '<script src="https://sheezy.art/app.js"></script>'
        '</body></html>',
      ),
      isFalse,
    );
    expect(
      sheezyHtmlUsable('<a href="/user/gallery/slug">x</a>'),
      isTrue,
    );
  });

  test('§1207 hidden read waits for painted gallery cards', () {
    expect(sheezyHiddenReadScript, contains('/gallery/'));
    expect(sheezyHiddenReadScript, contains('setTimeout'));
    expect(sheezyHiddenReadScript, contains('outerHTML'));
  });

  test('§1207 hidden document seeds cookies+storage via runner',
      () async {
    Map<String, String>? seededCookies;
    Map<String, String>? seededStorage;
    websitePageScriptRunner =
        ({
          required String pageUrl,
          required String script,
          bool waitForLoad = false,
          Map<String, String> seedCookies = const {},
          Map<String, String> seedWebStorage = const {},
        }) async {
          seededCookies = seedCookies;
          seededStorage = seedWebStorage;
          expect(pageUrl, 'https://sheezy.art/browse?q=%3Edate');
          expect(script, sheezyHiddenReadScript);
          return 'html:<a href="/user/gallery/slug">x</a>';
        };
    addTearDown(() => websitePageScriptRunner = null);
    final String? html = await sheezyHiddenDocument(
      'https://sheezy.art/browse?q=%3Edate',
      identityHeaders: const {'cookie': 'cf_clearance=abc'},
    );
    expect(html, contains('/gallery/'));
    expect(seededCookies, isNotNull);
    expect(seededStorage, isNotNull);
  });

  test('§1207 shell answer from runner reads as unusable', () async {
    websitePageScriptRunner =
        ({
          required String pageUrl,
          required String script,
          bool waitForLoad = false,
          Map<String, String> seedCookies = const {},
          Map<String, String> seedWebStorage = const {},
        }) async => 'html:<div>sheezy.art</div>';
    addTearDown(() => websitePageScriptRunner = null);
    expect(
      await sheezyHiddenDocument('https://sheezy.art/browse'),
      isNull,
    );
  });
}
