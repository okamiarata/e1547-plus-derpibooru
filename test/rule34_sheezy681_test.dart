import 'package:e1547/account/account.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/data/tumblr.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// §681 Rule34 r34-react still grey on Okami's tablet
/// (2026-12-18) + Sheezy guest does not work.
void main() {
  group('§681 Rule34 manual pair', () {
    test('complete pair only lights the check', () {
      expect(rule34ManualCredentials(userId: '42', apiKey: 'abc123XYZ_-'), (
        userId: '42',
        apiKey: 'abc123XYZ_-',
      ));
      expect(rule34ManualCredentials(userId: '', apiKey: 'abc123XYZ'), isNull);
      expect(rule34ManualCredentials(userId: '42', apiKey: ''), isNull);
      expect(
        rule34ManualCredentials(userId: 'okami', apiKey: 'abc123XYZ'),
        isNull,
      );
      expect(rule34ManualCredentials(userId: '42', apiKey: 'short'), isNull);
      expect(
        rule34ManualCredentials(userId: '42', apiKey: 'has spaces in it'),
        isNull,
      );
    });

    test('whole credential line pasted in either field', () {
      const String line = '&api_key=abc123XYZ&user_id=42';
      expect(rule34ManualCredentials(userId: '', apiKey: line), (
        userId: '42',
        apiKey: 'abc123XYZ',
      ));
      expect(rule34ManualCredentials(userId: line, apiKey: ''), (
        userId: '42',
        apiKey: 'abc123XYZ',
      ));
    });

    test('only r34-react, never the rejected variant as sign-in', () {
      expect(rule34LoginUrl, rule34ReactPreferencesUrl);
      expect(
        isRule34CapturePageUrl(Uri.parse(rule34ReactPreferencesUrl)),
        isTrue,
      );
      expect(sourceGuestAllowed('https://rule34.xxx'), isFalse);
      expect(sourceOffersApiKeyField('https://rule34.xxx'), isTrue);
    });

    testWidgets('manual form reports pair only when complete', (tester) async {
      ({String userId, String apiKey})? pair;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Rule34ManualCredentialsForm(onChanged: (p) => pair = p),
          ),
        ),
      );
      expect(find.text('user_id'), findsOneWidget);
      expect(find.text('api_key'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '42');
      expect(pair, isNull);
      await tester.enterText(find.byType(TextField).last, 'abc123XYZ');
      expect(pair, (userId: '42', apiKey: 'abc123XYZ'));
      await tester.enterText(find.byType(TextField).first, '');
      expect(pair, isNull);
    });
  });

  group('§681 Tumblr guest blog username', () {
    test('guest stays, only username, no API key field', () {
      expect(sourceGuestAllowed('https://www.tumblr.com'), isTrue);
      expect(sourceWebsiteSessionOnly('https://www.tumblr.com'), isTrue);
      expect(sourceOffersApiKeyField('https://www.tumblr.com'), isFalse);
    });

    test('blog username normalizes @, subdomain and URL', () {
      expect(normalizeTumblrBlogUsername('@OkamiArata'), 'okamiarata');
      expect(
        normalizeTumblrBlogUsername('okamiarata.tumblr.com'),
        'okamiarata',
      );
      expect(
        normalizeTumblrBlogUsername('https://okamiarata.tumblr.com/post/1'),
        'okamiarata',
      );
      expect(normalizeTumblrBlogUsername(''), isNull);
      expect(normalizeTumblrBlogUsername('www.tumblr.com'), isNull);
      expect(normalizeTumblrBlogUsername('not a blog!'), isNull);
    });

    test('user:<blog> search picks the other blog', () {
      expect(
        tumblrBlogName(
          username: 'mine',
          host: 'https://www.tumblr.com',
          tags: 'user:otherblog',
        ),
        'otherblog',
      );
      expect(
        tumblrBlogName(username: '@mine', host: 'https://www.tumblr.com'),
        'mine',
      );
      expect(
        tumblrBlogName(username: null, host: 'https://www.tumblr.com'),
        isNull,
      );
    });
  });

  group('§681 Sheezy guest removed', () {
    test('no guest, website session only, no API key field', () {
      expect(sourceGuestAllowed('https://sheezy.art'), isFalse);
      expect(sourceWebsiteSessionOnly('https://sheezy.art'), isTrue);
      expect(sourceOffersApiKeyField('https://sheezy.art'), isFalse);
      final CustomHostSource source = customHostGallerySourceForHost(
        'sheezy.art',
      )!;
      expect(source.signInMethod, 'Website session (required)');
    });

    test('old Anonymous is login-required warning, Sign in offered', () {
      const Identity anonymous = Identity(
        id: 9,
        host: 'https://sheezy.art',
        username: null,
        headers: null,
      );
      expect(identityLoginRequired(anonymous), isTrue);
      expect(identitySessionIssue(anonymous), IdentitySessionIssue.missing);
      expect(
        sessionErrorNeedsSignIn(
          'Sheezy.Art needs sign-in: guest browsing does not load',
        ),
        isTrue,
      );
      expect(hasCustomHostSession(null), isFalse);
      expect(
        hasCustomHostSession(const {'cookie': 'sessionid=abc123'}),
        isTrue,
      );
    });
  });
}
