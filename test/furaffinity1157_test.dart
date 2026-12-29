import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1157 FurAffinity fresh sign-in not expired', () {
    test('desktop feed page signed-in is not signed out', () {
      const String desktopFeed =
          '<body><nav><a href="/browse/">Browse</a>'
          '<a href="/user/someone/">Someone</a>'
          '<a href="/controls/profile/">Edit Profile</a>'
          '<a href="/logout/">Log Out</a></nav>'
          '<figure class="r-general t-image"></figure></body>';
      final user = furAffinityLoggedInUser(
        furAffinityParseHtml(desktopFeed),
      );
      expect(user?.username, 'someone');
    });

    test('login page still signed out', () {
      const String login =
          '<body><a href="/login/">Log In</a>'
          '<a href="/user/someone/">Someone</a></body>';
      expect(
        furAffinityLoggedInUser(furAffinityParseHtml(login)),
        isNull,
      );
    });

    test('error does not claim expired outright and legs log', () {
      final String shared = File(
        'lib/shared/data/furaffinity.dart',
      ).readAsStringSync();
      expect(shared, contains('did not accept the saved session'));
      final String client = File(
        'lib/post/data/client.dart',
      ).readAsStringSync();
      expect(client, contains("'FurAffinity leg'"));
      expect(client, contains("'leg': 'hidden'"));
    });
  });
}
