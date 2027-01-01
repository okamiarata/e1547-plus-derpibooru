import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/user/data/client.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1384: Comix own-profile lookup fell through to the
/// e621-shaped /users/<name>.json (404 in Okami's Android
/// log) while Dio served the list fine. Every known
/// non-booru sister without its own branch is swept.
void main() {
  test('§1384 comix own profile never hits /users/<name>.json', () async {
    for (final String host in [
      'https://comix.ws',
      'https://batcave.biz',
      'https://nhentai.net',
      'https://hentaidb.xyz',
      'https://tmohentai.app',
      'https://toonkotsu.com',
      'https://hanime.tv',
      // sheezy.art has its own custom-host profile branch
    ]) {
      final Dio dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) => handler.reject(
              DioException(requestOptions: options, error: 'network hit'),
            ),
          ),
        );
      final UserClient users = UserClient(
        dio: dio,
        identity: Identity(
          id: 1,
          host: host,
          username: 'someone',
          headers: null,
        ),
      );
      final user = await users.getByName(name: 'someone');
      expect(user.name, 'someone', reason: host);
      expect(user.avatarUrl, isNull, reason: host);
    }
  });

  test('§1384 comix hidden legs name executor budget', () {
    final String src = File('lib/post/data/comix.dart').readAsStringSync();
    expect(src, contains('timeout: const Duration(seconds: 25)'));
    expect(src, contains('kind=\${e.runtimeType}'));
  });
}
