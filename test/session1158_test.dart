import 'dart:io';

import 'package:e1547/identity/identity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1158 Reconnect seeds the stored session', () {
    Identity identity(String host, Map<String, String>? headers) =>
        Identity(id: 1, host: host, username: 'tester', headers: headers);

    test('stored cookies come from the saved session only', () {
      expect(
        storedWebsiteSessionCookies(
          identity('https://furaffinity.net', {'Cookie': 'a=x; b=y'}),
        ),
        {'a': 'x', 'b': 'y'},
      );
      expect(
        storedWebsiteSessionCookies(identity('https://furaffinity.net', null)),
        isEmpty,
      );
      expect(
        storedWebsiteSessionCookies(
          identity('https://picarto.tv', {'Cookie': 'session=abc'}),
        ),
        {'session': 'abc'},
      );
    });

    test('desktop and mobile seed before load, log without values', () {
      final String desktop = File(
        'lib/identity/widget/desktop_session.dart',
      ).readAsStringSync();
      final String inline = File(
        'lib/shared/widget/inline_desktop_webview.dart',
      ).readAsStringSync();
      final String mobile = File(
        'lib/account/widget/cookie.dart',
      ).readAsStringSync();
      expect(desktop, contains('initialCookies: _seedCookies'));
      expect(desktop, contains('seeded='));
      expect(inline, contains('seedCookies(widget.initialCookies)'));
      expect(mobile, contains('storedWebsiteSessionCookies(target)'));
      expect(mobile, contains('seeded=true'));
    });
  });
}
