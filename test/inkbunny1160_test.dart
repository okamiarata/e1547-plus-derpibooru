import 'dart:io';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';
void main() {
  group('§1160 Inkbunny PC sign-in', () {
    test('signed page proves, guest does not', () {
      const html = '<a href="submissionsunread_process.php">Unread</a>'
          '<input id="general-global_token" value="x">'
          '<a href="/someone">someone</a>';
      expect(inkbunnyCaptureSessionReady(cookies: const {'sess':'x'}, pageHtml: html, expectedUsername: 'someone'), isTrue);
      expect(inkbunnyCaptureSessionReady(cookies: const {'sess':'x'}, pageHtml: '<a href="login.php">Login</a>', expectedUsername: 'someone'), isFalse);
    });
    test('desktop capture uses login page and own proof', () {
      final s = File('lib/identity/widget/desktop_session.dart').readAsStringSync();
      // §1166: login page via shared initial-url helper.
      expect(s, contains('inkbunnyCaptureInitialUrl'));
      expect(s, contains('inkbunnyCaptureSessionReady('));
    });
  });
}
