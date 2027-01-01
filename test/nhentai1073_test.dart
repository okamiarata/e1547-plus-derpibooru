import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => websitePageScriptRunner = null);

  test('§1073 PC hidden leg waits load, warm retry confirms', () async {
    int calls = 0;
    final List<bool> waits = [];
    websitePageScriptRunner =
        ({required pageUrl, required script, seedCookies = const {}, seedWebStorage = const {}, waitForLoad = false}) async {
          calls++;
          waits.add(waitForLoad);
          if (calls == 1) {
            return jsonEncode({'status': 403, 'body': '<html>wall</html>'});
          }
          return jsonEncode({
            'status': 200,
            'body': jsonEncode({'favorited': true}),
          });
        };
    final Dio dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            expect(options.headers['x-csrftoken'], 'tok');
            // §1312 like HAR: no X-Requested-With.
            expect(options.headers.containsKey('X-Requested-With'), isFalse);
            handler.reject(
              DioException(
                requestOptions: options,
                response: Response<dynamic>(
                  requestOptions: options,
                  statusCode: 403,
                ),
                type: DioExceptionType.badResponse,
              ),
            );
          },
        ),
      );
    await nhentaiSetFavorite(
      dio,
      648905,
      favorite: true,
      hasSession: true,
      cookie: 'session=x; csrftoken=tok; cf_clearance=fixture',
    );
    expect(calls, 2);
    expect(waits, [true, true]);
  });

  test('§1073 script csrf sources, guest honest', () async {
    final String script = nhentaiFavoriteHiddenScript(
      galleryId: 648905,
      favorite: true,
    );
    expect(script, contains('meta[name="csrf-token"]'));
    expect(script, contains('csrfmiddlewaretoken'));
    int calls = 0;
    websitePageScriptRunner =
        ({required pageUrl, required script, seedCookies = const {}, seedWebStorage = const {}, waitForLoad = false}) async {
          calls++;
          return '{}';
        };
    await expectLater(
      nhentaiSetFavorite(Dio(), 648905, favorite: true, hasSession: false),
      throwsA(isA<NhentaiException>()),
    );
    expect(calls, 0);
    final String src = File('lib/post/data/nhentai.dart').readAsStringSync();
    expect(src, contains('waitForLoad: true'));
  });
}
