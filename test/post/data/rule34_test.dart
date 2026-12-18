import 'dart:io';

import 'package:e1547/account/account.dart';
import 'package:e1547/app/data/link.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/harness.dart';

/// Rule34 (Kurosearch) tests (§210). Synthetic dapi shapes;
/// nothing touches the live site or any real key.
void main() {
  setUpAll(initializeTestApp);

  test('preset is NSFW by default and General', () {
    final SourcePreset preset = sourcePresets.singleWhere(
      (preset) => preset.name == 'Rule34 (Kurosearch)',
    );
    expect(preset.host, 'https://rule34.xxx');
    // §445: the preset is Kurosearch only — no plain
    // "Rule34" preset beside it.
    expect(sourcePresets.where((p) => p.name == 'Rule34'), isEmpty);
    expect(sourcePresets.where((p) => p.host.contains('rule34')), hasLength(1));
    expect(preset.isRule34, isTrue);
    expect(isNsfwClassifiedSourceHost(preset.host), isTrue);
    expect(sourceCategoryForHost(preset.host), SourceCategory.general);
    expect(isRule34Host('https://api.rule34.xxx'), isTrue);
    expect(isRule34Host('https://rule34.xxx.evil.example'), isFalse);
  });

  test('credential line parses user_id and api_key', () {
    final parsed = parseRule34Credentials('&api_key=abc123&user_id=42');
    expect(parsed.userId, '42');
    expect(parsed.apiKey, 'abc123');
    expect(parseRule34Credentials('barekey').apiKey, 'barekey');
  });

  test('§502 credentials never parse from rule34.xxx page', () {
    const String page =
        '<textarea>&amp;api_key=abc123XYZ&amp;user_id=42</textarea>';
    expect(
      parseRule34CredentialsFromPage(
        page,
        pageUrl: 'https://rule34.xxx/index.php?page=account&s=options',
      ),
      isNull,
    );
    expect(
      rule34CaptureSessionReady(
        pageHtml: page,
        pageUrl: 'https://rule34.xxx/index.php?page=account&s=options',
      ),
      isFalse,
    );
    // Signed in alone / empty key / Google page: not ready.
    expect(
      rule34CaptureSessionReady(
        pageHtml: '<a>Logout</a>',
        pageUrl: rule34BaseUrl,
      ),
      isFalse,
    );
    expect(
      parseRule34CredentialsFromPage(
        '<textarea>&amp;api_key=&amp;user_id=42</textarea>',
        pageUrl: rule34KurosearchAccountUrl,
      ),
      isNull,
    );
    expect(
      parseRule34CredentialsFromPage(
        page,
        pageUrl: 'https://accounts.google.com/signin',
      ),
      isNull,
    );
  });

  test('§254 credentials parse from Kurosearch Account', () {
    // Capture-probe synthetic lines from typed fields.
    final probe = parseRule34CredentialsFromPage(
      'api_key=abc123XYZ\nuser_id=42',
      pageUrl: rule34KurosearchAccountUrl,
    );
    expect(probe?.userId, '42');
    expect(probe?.apiKey, 'abc123XYZ');
    expect(
      rule34CaptureSessionReady(
        pageHtml: 'api_key=abc123XYZ\nuser_id=42',
        pageUrl: rule34KurosearchAccountUrl,
      ),
      isTrue,
    );
    // JSON-ish web-storage shape.
    final stored = parseRule34CredentialsFromPage(
      '{"apiKey":"abc123XYZ","userId":"42"}',
      pageUrl: rule34KurosearchAccountUrl,
    );
    expect(stored?.userId, '42');
    expect(stored?.apiKey, 'abc123XYZ');
    // Same text on any other github.io page: not read.
    expect(
      parseRule34CredentialsFromPage(
        'api_key=abc123XYZ\nuser_id=42',
        pageUrl: 'https://kurozenzen.github.io/other/',
      ),
      isNull,
    );
    expect(rule34LoginUrl, rule34KurosearchAccountUrl);
  });

  test('§351 blank/grey capture needs fallback, real page does not', () {
    expect(
      rule34CaptureNeedsFallback(
        pageHtml: '<html><body><div id="root"></div></body></html>',
        pageUrl: rule34KurosearchAccountUrl,
      ),
      isTrue,
    );
    expect(
      rule34CaptureNeedsFallback(
        pageHtml: 'This browser or app may not be secure',
        pageUrl: 'https://accounts.google.com/signin',
      ),
      isTrue,
    );
    expect(
      rule34CaptureNeedsFallback(
        pageHtml:
            '<body>Kurosearch Account API credentials '
            'Save your user id and api key for your account</body>',
        pageUrl: rule34KurosearchAccountUrl,
      ),
      isFalse,
    );
    // Complete credentials never need the fallback.
    expect(
      rule34CaptureNeedsFallback(
        pageHtml: 'api_key=abc123XYZ&user_id=42',
        pageUrl: rule34KurosearchAccountUrl,
      ),
      isFalse,
    );
  });

  test('§527 grey SPA shell needs fallback despite head/noscript text', () {
    // Phone 2026-12-16: grey Preferences, dim check, no
    // banner — head title/meta + noscript boilerplate used
    // to pass the whole-document text count.
    const String shell =
        '<html><head><title>r34-react</title> '
        '<meta name="description" content="A modern tag-based '
        ' rule 34 browsing site focused on simplicity"></head> '
        '<body><noscript>You need to enable JavaScript to run '
        'this app.</noscript><div id="root"></div></body></html>';
    expect(
      rule34CaptureNeedsFallback(
        pageHtml: shell,
        pageUrl: rule34KurosearchAccountUrl,
      ),
      isTrue,
    );
    // A rendered Preferences body never trips it.
    expect(
      rule34CaptureNeedsFallback(
        pageHtml:
            '<html><head><title>r34-react</title></head><body>'
            'Preferences API credentials user_id api_key Save '
            '</body></html>',
        pageUrl: rule34KurosearchAccountUrl,
      ),
      isFalse,
    );
  });

  test('§527 pair parses from generic-key JSON storage shapes', () {
    // Probe emits storage values carrying the pair even
    // under a generic key; parser reads plain and escaped
    // JSON. Still Kurosearch only, never rule34.xxx.
    expect(rule34CaptureProbeScript, contains(r'/api_?key|user_?id/i'));
    final plain = parseRule34CredentialsFromPage(
      '{"preferences":{"apiKey":"abc123XYZ","userId":42}}',
      pageUrl: rule34KurosearchAccountUrl,
    );
    expect(plain?.userId, '42');
    expect(plain?.apiKey, 'abc123XYZ');
    final escaped = parseRule34CredentialsFromPage(
      r'{\"apiKey\":\"abc123XYZ\",\"userId\":\"42\"}',
      pageUrl: rule34KurosearchAccountUrl,
    );
    expect(escaped?.userId, '42');
    expect(escaped?.apiKey, 'abc123XYZ');
    expect(
      parseRule34CredentialsFromPage(
        '{"apiKey":"abc123XYZ","userId":42}',
        pageUrl: 'https://rule34.xxx/index.php?page=account&s=options',
      ),
      isNull,
    );
    // Recovery drops service workers/Cache Storage only —
    // never localStorage, where Preferences keeps values.
    expect(rule34CaptureRecoveryScript, contains('getRegistrations'));
    expect(rule34CaptureRecoveryScript, contains('caches.delete'));
    expect(rule34CaptureRecoveryScript, isNot(contains('localStorage')));
  });

  test('§352 guest explanation names own credentials, no borrowed backend', () {
    expect(rule34GuestExplanation, contains('no guest mode'));
    expect(rule34GuestExplanation, contains('your own user_id and api_key'));
    expect(rule34GuestExplanation, contains('will not borrow'));
    expect(rule34GuestExplanation, contains('Kurosearch Account'));
    expect(rule34GuestExplanation, isNot(contains('Account options')));
  });

  test('§211 cookies harvest only from rule34.xxx, never Google', () {
    expect(
      captureUrlsForHost(
        'https://rule34.xxx',
        currentUrl: 'https://accounts.google.com/signin',
      ),
      ['https://www.rule34.xxx', 'https://rule34.xxx'],
    );
    final List<Cookie> scoped = scopeCaptureHarvest([
      (
        origin: 'https://accounts.google.com',
        cookies: [Cookie('SID', 'google')],
      ),
      (origin: 'https://rule34.xxx', cookies: [Cookie('user_id', '42')]),
    ]);
    expect(scoped.map((c) => c.name), ['user_id']);
  });

  test('links parse post, search and favorites', () {
    expect(
      parseRule34Link(
        'https://rule34.xxx/index.php?page=post&s=view&id=123',
      )?.postId,
      123,
    );
    expect(
      parseRule34Link(
        'https://rule34.xxx/index.php?page=post&s=list&tags=red_panda',
      )?.searchTags,
      'red_panda',
    );
    expect(
      parseRule34Link(
        'https://rule34.xxx/index.php?page=favorites&s=view&id=42',
      )?.searchTags,
      'fav:42',
    );
    const E621LinkParser parser = E621LinkParser();
    final Link? link = parser.parse(
      'https://rule34.xxx/index.php?page=post&s=view&id=123',
    );
    expect(link?.type, LinkType.post);
    expect(link?.host, 'https://rule34.xxx');
  });

  Map<String, dynamic> postJson({
    String rating = 'explicit',
    String tags = 'red_panda solo',
  }) => {
    'id': 123,
    'owner': 'some_artist',
    'creator_id': 42,
    'file_url': 'https://us.rule34.xxx/images/1/abc.mp4',
    'sample_url': 'https://us.rule34.xxx/samples/1/sample_abc.jpg',
    'preview_url': 'https://us.rule34.xxx/thumbnails/1/thumbnail_abc.jpg',
    'width': 1920,
    'height': 1080,
    'tags': tags,
    'rating': rating,
    'score': 10,
    'source': 'https://example.com/original',
    'parent_id': 0,
    'has_children': 'false',
    'comment_count': 2,
    'change': 1767225600,
  };

  test('parser maps dapi post', () {
    final Post post = rule34PostFromJson(postJson());
    expect(post.id, 123);
    expect(post.ext, 'mp4');
    expect(post.rating, Rating.e);
    expect(post.uploaderName, 'some_artist');
    expect(post.tags['general'], contains('red_panda'));
    expect(post.sources.first, contains('s=view&id=123'));
  });

  test('hard prohibition: questionable/explicit minor blocked, safe kept', () {
    final Post blocked = rule34PostFromJson(
      postJson(rating: 'questionable', tags: 'loli solo'),
    );
    expect(postIsProhibited(host: 'https://rule34.xxx', post: blocked), isTrue);
    final Post safe = rule34PostFromJson(
      postJson(rating: 'safe', tags: 'child solo'),
    );
    expect(postIsProhibited(host: 'https://rule34.xxx', post: safe), isFalse);
  });
}
