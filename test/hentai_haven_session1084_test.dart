import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1084 Hentai Haven session detection Android', () {
    test('cms user-status parser: signed only on explicit auth', () {
      expect(
        hentaiHavenUserStatusSignedIn({
          'data': {'isAuthenticated': true},
        }),
        isTrue,
      );
      expect(
        hentaiHavenUserStatusSignedIn('{"data":{"isAuthenticated":true}}'),
        isTrue,
      );
      expect(hentaiHavenUserStatusSignedIn({'authenticated': true}), isTrue);
      // Guest never lights (§728).
      expect(
        hentaiHavenUserStatusSignedIn({
          'data': {'isAuthenticated': false},
        }),
        isFalse,
      );
      expect(hentaiHavenUserStatusSignedIn({'data': null}), isFalse);
      expect(hentaiHavenUserStatusSignedIn('error'), isFalse);
      expect(hentaiHavenUserStatusSignedIn(null), isFalse);
    });

    test('in-page probe asks cms with live cookies and retries guest', () {
      expect(
        hentaiHavenUserStatusProbeScript,
        contains('cms.hentaihaven.xxx/api/v1/user-status'),
      );
      expect(
        hentaiHavenUserStatusProbeScript,
        contains("credentials: 'include'"),
      );
      expect(hentaiHavenUserStatusProbeScript, contains('8000'));
      expect(hentaiHavenUserStatusProbeScript, contains("'signed'"));
    });

    test('DOM proof still needs Sign out; guest home stays opaque', () {
      bool ready(String html, Map<String, String> cookies) =>
          customHostCaptureSessionReady(
            cookies: cookies,
            pageHtml: html,
            pageUrl: 'https://hentaihaven.xxx/',
            host: 'hentaihaven.xxx',
          );
      // Mobile signed-in home, sidebar closed: no
      // Sign out in visible text — DOM alone must
      // not light; the cms leg is the proof.
      expect(
        ready('HENTAI HAVEN Trending Add to List RECENTLY UPDATED', {
          'hh_session': 'x',
        }),
        isFalse,
      );
      expect(ready('ACCOUNT Sign out', {'hh_session': 'x'}), isTrue);
      expect(ready('Sign in Register', {'hh_session': 'x'}), isFalse);
    });

    test('capture pages run in-page leg and log SessionDetect', () {
      final String widget = File(
        'lib/studio/widget/streaming_sources.dart',
      ).readAsStringSync();
      expect(widget, contains('hentaiHavenUserStatusProbeScript'));
      expect(widget, contains('hentaiHavenUserStatusSignedIn'));
      // Mobile + desktop legs.
      expect('hentaiHavenUserStatusProbeScript'.allMatches(widget).length, 2);
      expect(widget, contains("Logger('SessionDetect')"));
      // Save still only on manual tap.
      expect(widget, contains('opacity: ready ? 1 : 0.35'));
    });
  });
}
