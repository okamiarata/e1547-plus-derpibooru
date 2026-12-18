import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/upload/upload.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// §680 (Okami 2026-12-18): Yerf VCL has login, Inkbunny
/// Anonymous thumbs hexagon, Weasyl Anonymous failed.
void main() {
  group('§680 Yerf VCL login', () {
    test('embedded sign-in opens Account API Keys; guest stays', () {
      expect(
        ClientFactory().apiKeysUrl('https://vcl.yerf.org'),
        yerfVclApiKeysUrl,
      );
      expect(sourceGuestAllowed('https://vcl.yerf.org'), isTrue);
      expect(sourceOffersApiKeyField('https://vcl.yerf.org'), isTrue);
    });

    test('/me owner username parsed for validation', () {
      expect(
        yerfVclMeUsername({
          'user': {'id': 42, 'username': 'okamiarata'},
        }),
        'okamiarata',
      );
      expect(yerfVclMeUsername(null), isNull);
      expect(yerfVclMeUsername({'user': {}}), isNull);
    });

    test('status: guest ok, named+key ok, named no key warning', () {
      Identity id(String? user, Map<String, String>? headers) => Identity(
        id: 1,
        host: 'https://vcl.yerf.org',
        username: user,
        headers: headers,
      );
      expect(identityStatus(id(null, null)), IdentityStatus.ok);
      expect(
        identityStatus(id('okamiarata', {yerfVclApiKeyHeader: 'k'})),
        IdentityStatus.ok,
      );
      expect(identityStatus(id('okamiarata', null)), IdentityStatus.warning);
      // Read-only API: no like/fav write, out of Submit.
      expect(isUploadTargetListed(id('okamiarata', null)), isFalse);
    });
  });

  group('§680 Inkbunny sid root cause', () {
    test('baked-in sid replaced by current, cache key sid-free', () {
      registerInkbunnyMediaSid('CURRENT');
      const String baked =
          'https://inkbunny.net/thumbnails/large/art.jpg?sid=EXPIRED';
      expect(
        resolveMediaUrl(baked),
        'https://inkbunny.net/thumbnails/large/art.jpg?sid=CURRENT',
      );
      expect(mediaCacheKeyForUrl(baked), isNot(contains('EXPIRED')));
      expect(mediaCacheKeyForUrl(baked), contains('inkbunny-sid-gen'));
      registerInkbunnyMediaSid(null);
    });
  });

  group('§680 Weasyl guest/API key honest', () {
    test('Anonymous never sends a stale key', () {
      expect(
        weasylApiKeyForIdentity(null, {weasylApiKeyHeader: 'stale'}),
        isNull,
      );
      expect(
        weasylApiKeyForIdentity('', {weasylApiKeyHeader: 'stale'}),
        isNull,
      );
      expect(
        weasylApiKeyForIdentity('okamiarata', {weasylApiKeyHeader: ' k '}),
        'k',
      );
      expect(
        ClientFactory().apiKeysUrl('https://www.weasyl.com'),
        weasylApiKeysUrl,
      );
      expect(sourceGuestAllowed('https://www.weasyl.com'), isTrue);
    });

    test('whoami username + status matrix', () {
      expect(weasylWhoamiUsername({'login': 'okamiarata'}), 'okamiarata');
      expect(weasylWhoamiUsername(null), isNull);
      Identity id(String? user, Map<String, String>? headers) => Identity(
        id: 1,
        host: 'https://www.weasyl.com',
        username: user,
        headers: headers,
      );
      expect(identityStatus(id(null, null)), IdentityStatus.ok);
      expect(
        identityStatus(id('okamiarata', {weasylApiKeyHeader: 'k'})),
        IdentityStatus.ok,
      );
      expect(identityStatus(id('okamiarata', null)), IdentityStatus.warning);
    });
  });

  group('§680 PawPalz sign-in crash + F-List guest', () {
    testWidgets('PawPalz capture page builds, no Null check', (tester) async {
      late Widget page;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              page = customHostWebSessionCapturePage(
                context,
                Identity(
                  id: 7,
                  host: 'https://www.pawpalz.us',
                  username: 'okamiarata',
                  headers: null,
                ),
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(page, isNotNull);
      expect(sourceGuestAllowed('https://www.pawpalz.us'), isFalse);
      expect(sourceOffersApiKeyField('https://www.pawpalz.us'), isFalse);
    });

    // §682 Okami 2026-12-18: Hanime Sign in Null check on
    // the installed build — same website-session preset
    // fallback as PawPalz, proven for Hanime itself.
    testWidgets('Hanime capture page builds, no Null check', (tester) async {
      late Widget page;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              page = customHostWebSessionCapturePage(
                context,
                Identity(
                  id: 8,
                  host: 'https://hanime.tv',
                  username: 'okamiarata',
                  headers: null,
                ),
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(page, isNotNull);
      expect(sourceOffersApiKeyField('https://hanime.tv'), isFalse);
    });

    test('Pixiv guest real, challenge offers Sign in', () {
      // §660 evidence: public Discovery answered 200 in a
      // desktop browser; the tablet browser check is a
      // device challenge, not forced login. Guest stays,
      // R-18 stays session-only, and the challenge error
      // must classify as sign-in so the button shows.
      expect(sourceGuestAllowed('https://www.pixiv.net'), isTrue);
      expect(sessionErrorNeedsSignIn(pixivChallengeHelp), isTrue);
      expect(sessionErrorNeedsSignIn('F-List needs sign-in'), isTrue);
    });

    test('F-List: no guest, Anonymous warning not ok', () {
      expect(sourceGuestAllowed('https://www.f-list.net'), isFalse);
      expect(
        identityStatus(
          Identity(
            id: 8,
            host: 'https://www.f-list.net',
            username: null,
            headers: null,
          ),
        ),
        IdentityStatus.warning,
      );
    });
  });
}
