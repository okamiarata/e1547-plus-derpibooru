import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/user/data/client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1165 log: Ver guest profile never hits /users/<name>.json',
      () async {
    for (final String host in [
      'https://vercomicsporno.com',
      'https://vermangasporno.com',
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
      expect(user.name, 'someone');
      expect(user.avatarUrl, isNull);
      await expectLater(users.get(id: 1), throwsUnsupportedError);
      await expectLater(users.page(), throwsUnsupportedError);
    }
  });
}
