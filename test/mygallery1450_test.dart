import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/post/data/mygallery.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

Dio _dioReturning(List<String> bodies, List<String> seen) {
  var i = 0;
  return Dio()
    ..interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          seen.add(options.path);
          handler.resolve(
            Response<dynamic>(
              requestOptions: options,
              statusCode: 200,
              data: bodies[i++],
            ),
          );
        },
      ),
    );
}

Map<String, String> _headers() => {
  'cookie': 'session=abc',
  customHostWebStorageSessionHeader: jsonEncode({'token': 't'}),
};

void main() {
  tearDown(() => websitePageScriptRunner = null);

  test('§1450 script maps site status, pre-checks, reads back', () {
    final script = myGalleryLikeScript(42, favorite: true);
    expect(script, contains("status === '0'"));
    expect(script, contains("status === '1' ? '1' : '0'"));
    expect(script, contains('.js__modify_favorite'));
    expect(script, contains("before.user !== '1'"));
    expect(script, contains('favourite_added'));
    expect(script, contains('readback'));
    expect(script, contains('favStatus'));
  });

  test('§1450 Dio removed code confirms unlike, no re-toggle', () async {
    final seen = <String>[];
    await myGallerySetFavorite(
      _dioReturning(['{"status":"2"}'], seen),
      'myhentaigallery.com',
      42,
      favorite: false,
      hasSession: true,
      sessionHeaders: _headers(),
    );
    expect(seen, hasLength(1));
  });

  test('§1450 Dio status 0 is No data, falls to hidden', () async {
    final seen = <String>[];
    var hiddenRan = false;
    websitePageScriptRunner =
        ({
          required pageUrl,
          required script,
          waitForLoad = false,
          timeout,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          hiddenRan = true;
          return '{"outcome":"ok","http":200,"favStatus":"1"}';
        };
    await myGallerySetFavorite(
      _dioReturning(['{"status":"0"}'], seen),
      'myhentaigallery.com',
      42,
      favorite: true,
      hasSession: true,
      sessionHeaders: _headers(),
    );
    expect(seen, hasLength(1));
    expect(hiddenRan, isTrue);
  });
}
