import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => websitePageScriptRunner = null);

  test('§1098 duplicate cookie names keep first pair', () {
    expect(
      nhentaiDedupeCookie(
        'sessionid=new; csrftoken=a; sessionid=old; csrftoken=b',
      ),
      'sessionid=new; csrftoken=a',
    );
  });

  test('§1098 hidden script scans storage token in-page', () {
    final String script = nhentaiFavoriteHiddenScript(
      galleryId: 709449,
      favorite: true,
    );
    expect(script, contains('localStorage'));
    expect(script, contains("'Bearer ' + token"));
    expect(script, contains('auth: auth'));
    // Token values never ride the envelope.
    expect(script, isNot(contains('token: token')));
  });

  test('§1098 storage auth envelope confirms favourite', () async {
    websitePageScriptRunner =
        ({required pageUrl, required script, waitForLoad = false, seedCookies = const {}}) async =>
            jsonEncode({
              'status': 200,
              'body': jsonEncode({'favorited': true}),
              'auth': 'storage',
            });
    final Dio dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            handler.reject(
              DioException(
                requestOptions: options,
                response: Response<dynamic>(
                  requestOptions: options,
                  statusCode: 401,
                ),
                type: DioExceptionType.badResponse,
              ),
            );
          },
        ),
      );
    await nhentaiSetFavorite(
      dio,
      709449,
      favorite: true,
      hasSession: true,
      cookie: 'sessionid=x; sessionid=y',
    );
  });
}
