import 'package:e1547/post/data/custom_hosts.dart';
import 'package:e1547/shared/data/website_document.dart';
import 'package:flutter_test/flutter_test.dart';

// §1236 (Okami 2026-12-30 16:22 CST, PC build
// §1190–§1221: «No carga sheezy art»): that build
// lacks the §1223 async-predicate spelling, so the
// headless runner leg died before the bridge answer
// and the throw was final. Runner failure or shell
// now falls to the seeded reader leg.
void main() {
  tearDown(() {
    websitePageScriptRunner = null;
    websiteDocumentReader = null;
  });

  test('§1236 runner throw falls to seeded reader', () async {
    websitePageScriptRunner =
        ({
          required String pageUrl,
          required String script,
          bool waitForLoad = false,
          Map<String, String> seedCookies = const {},
          Map<String, String> seedWebStorage = const {},
        }) async => throw StateError(
          'PlatformException(failed to evaluate '
          'javascript., Unsupported result type)',
        );
    Map<String, String>? seededCookies;
    Map<String, String>? seededStorage;
    websiteDocumentReader =
        ({
          required String host,
          required String url,
          Map<String, String> seedCookies = const {},
          Map<String, String> seedWebStorage = const {},
        }) async {
          expect(host, 'https://sheezy.art');
          seededCookies = seedCookies;
          seededStorage = seedWebStorage;
          return '<a href="/user/gallery/slug">x</a>';
        };
    final String? html = await sheezyHiddenDocument(
      'https://sheezy.art/browse?q=%3Edate',
      identityHeaders: const {'cookie': 'cf_clearance=abc'},
    );
    expect(html, contains('/gallery/'));
    expect(seededCookies, isNotNull);
    expect(seededStorage, isNotNull);
  });

  test('§1236 runner shell falls to seeded reader', () async {
    websitePageScriptRunner =
        ({
          required String pageUrl,
          required String script,
          bool waitForLoad = false,
          Map<String, String> seedCookies = const {},
          Map<String, String> seedWebStorage = const {},
        }) async => 'html:<div>sheezy.art</div>';
    websiteDocumentReader =
        ({
          required String host,
          required String url,
          Map<String, String> seedCookies = const {},
          Map<String, String> seedWebStorage = const {},
        }) async => '<a href="/user/gallery/slug">x</a>';
    expect(
      await sheezyHiddenDocument('https://sheezy.art/browse'),
      contains('/gallery/'),
    );
  });

  test('§1236 runner throw with no reader propagates', () async {
    websitePageScriptRunner =
        ({
          required String pageUrl,
          required String script,
          bool waitForLoad = false,
          Map<String, String> seedCookies = const {},
          Map<String, String> seedWebStorage = const {},
        }) async => throw StateError('bridge died');
    await expectLater(
      sheezyHiddenDocument('https://sheezy.art/browse'),
      throwsStateError,
    );
  });

  test('§1236 both legs unusable stays null, never shell', () async {
    websitePageScriptRunner =
        ({
          required String pageUrl,
          required String script,
          bool waitForLoad = false,
          Map<String, String> seedCookies = const {},
          Map<String, String> seedWebStorage = const {},
        }) async => 'error:login';
    websiteDocumentReader =
        ({
          required String host,
          required String url,
          Map<String, String> seedCookies = const {},
          Map<String, String> seedWebStorage = const {},
        }) async => '<div>Sign in to Sheezy</div>';
    expect(
      await sheezyHiddenDocument('https://sheezy.art/browse'),
      isNull,
    );
  });
}
