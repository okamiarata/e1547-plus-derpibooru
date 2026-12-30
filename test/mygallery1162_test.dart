import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/data/mygallery.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/data/client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => websiteDocumentReader = null);

  test('§1162 usable rejects wall and empty', () {
    expect(myGalleryHtmlUsable('<html>works</html>'), isTrue);
    expect(myGalleryHtmlUsable('Just a moment...'), isFalse);
    expect(myGalleryHtmlUsable('cf-challenge'), isFalse);
    expect(myGalleryHtmlUsable('  '), isFalse);
  });

  test('§1162 hidden leg only own host, wall unusable', () async {
    websiteDocumentReader = ({required host, required url, seedCookies = const {}, seedWebStorage = const {}}) async =>
        '<html>real</html>';
    expect(
      await myGalleryHiddenDocument(
        'myhentaigallery.com',
        'https://myhentaigallery.com/gpage/1',
      ),
      contains('real'),
    );
    expect(
      await myGalleryHiddenDocument(
        'myhentaigallery.com',
        'https://mymangagallery.com/gpage/1',
      ),
      isNull,
    );
    websiteDocumentReader = ({required host, required url, seedCookies = const {}, seedWebStorage = const {}}) async =>
        'Checking your browser';
    expect(
      await myGalleryHiddenDocument(
        'mymangagallery.com',
        'https://mymangagallery.com/gpage/1',
      ),
      isNull,
    );
  });

  test('§1162 walled error honest, session kept', () {
    final String e = myGalleryWalledError('myhentaigallery.com', status: 403);
    expect(e, contains('HTTP 403'));
    expect(e, contains('no se borró'));
  });

  test('§1162 log: own profile never hits /users/<name>.json', () async {
    for (final String host in [
      'https://myhentaigallery.com',
      'https://mymangagallery.com',
    ]) {
      final Dio dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) =>
                handler.reject(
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
