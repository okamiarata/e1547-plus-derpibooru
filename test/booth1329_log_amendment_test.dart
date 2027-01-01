import 'dart:io';

import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1329 log amendment BOOTH saved yet seeded=0', () {
    // Okami 2026-12-31 19:14 CST, PC build §1310–§1321:
    // SessionSave booth.pm outcome=saved with the plaza
    // cookie in page, then BoothFeed dio 401, BoothLike
    // dio 422, hidden legs seeded=0 storage=0, and
    // SessionDetect still stored=absent. The jar can sit
    // under BOTH `Cookie` (family sync) and `cookie`
    // (desktop saver); first-match readers kept the
    // stale jar without the plaza session.
    const Map<String, String> duplicated = {
      'Cookie': 'PHPSESSID=123_token; adult=t',
      'cookie': '_plaza_session_nktz7u=signed; adult=t',
    };

    test('merged stored header sees the saved plaza', () {
      final String? merged = pixivFamilyStoredCookieHeader(duplicated);
      expect(merged, contains('_plaza_session_nktz7u=signed'));
      expect(merged, contains('PHPSESSID=123_token'));
      expect(hasPixivFamilySession(duplicated, 'booth.pm'), isTrue);
      expect(
        hasStoredWebsiteSession(
          const Identity(
            id: 1,
            host: 'https://booth.pm',
            username: 'tester',
            headers: duplicated,
          ),
        ),
        isTrue,
      );
    });

    test('hidden seed is no longer empty', () {
      expect(
        boothSeedCookies(duplicated).keys,
        contains('_plaza_session_nktz7u'),
      );
      // Order flipped (new key first) heals the same way.
      const Map<String, String> flipped = {
        'cookie': '_plaza_session_nktz7u=signed',
        'Cookie': 'PHPSESSID=123_token',
      };
      expect(boothSeedCookies(flipped).keys, contains('_plaza_session_nktz7u'));
    });

    test('saver and family sync canonicalize/read merged', () {
      final String desktop = File(
        'lib/identity/widget/desktop_session.dart',
      ).readAsStringSync();
      expect(desktop, contains('pixivFamilyStoredCookieHeader(headers)'));
      expect(
        desktop,
        contains(
          "headers.removeWhere((key, value) => key.toLowerCase() == 'cookie')",
        ),
      );
      final String database = File(
        'lib/identity/data/database.dart',
      ).readAsStringSync();
      expect(database, contains('pixivFamilyStoredCookieHeader(item.headers)'));
      expect(
        database,
        isNot(
          contains(".where((entry) => entry.key.toLowerCase() == 'cookie')"),
        ),
      );
    });
  });
}
