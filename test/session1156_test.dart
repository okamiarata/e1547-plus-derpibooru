import 'dart:io';

import 'package:e1547/identity/identity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1156 stored web session shows on reopening sign-in', () {
    Identity identity(String host, Map<String, String>? headers) =>
        Identity(id: 1, host: host, username: 'tester', headers: headers);

    test('Picarto reference and sisters answer through one helper', () {
      expect(
        hasStoredWebsiteSession(
          identity('https://picarto.tv', {'Cookie': 'session=abc'}),
        ),
        isTrue,
      );
      expect(
        hasStoredWebsiteSession(
          identity('https://furaffinity.net', {'Cookie': 'a=x; b=y'}),
        ),
        isTrue,
      );
      expect(
        hasStoredWebsiteSession(identity('https://furaffinity.net', null)),
        isFalse,
      );
      expect(
        hasStoredWebsiteSession(
          identity('https://tailspace.com', {'Cookie': 'session=abc'}),
        ),
        isTrue,
      );
      expect(
        hasStoredWebsiteSession(identity('https://picarto.tv', null)),
        isFalse,
      );
    });

    test('desktop and mobile capture both banner the saved session', () {
      final String desktop = File(
        'lib/identity/widget/desktop_session.dart',
      ).readAsStringSync();
      final String mobile = File(
        'lib/account/widget/cookie.dart',
      ).readAsStringSync();
      expect(desktop, contains('hasStoredWebsiteSession(widget.identity)'));
      expect(desktop, contains('already saved in FluffyHoofs'));
      expect(desktop, contains('stored='));
      expect(
        mobile,
        contains('hasStoredWebsiteSession(widget.targetIdentity!)'),
      );
      expect(mobile, contains('already saved in FluffyHoofs'));
    });
  });
}
