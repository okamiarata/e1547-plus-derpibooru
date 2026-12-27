import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1087 (Okami 2026-12-26 18:09 CST: «Y da error
/// al dar like, al igual que tmohentai»): TMOHentai
/// only had the saved-cookie Dio leg; nhentai's
/// hidden retry died on non-JSON envelopes.
const String _slug = 'library/doujinshi/23800/obra';

String _detail({String? active}) =>
    '<html><head><meta name="csrf-token" content="tok"></head>'
    '<body><div id="status-btn-group" '
    'data-url="https://tmohentai.app/manga/23800/status">'
    '<button class="status-btn${active == 'favorite' ? ' active' : ''}" '
    'data-status="favorite">Favorito</button>'
    '<button class="status-btn" data-status="pending">Pendiente</button>'
    '</div></body></html>';

class _TmoAdapter implements HttpClientAdapter {
  String? active;
  int gets = 0;
  int posts = 0;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.method == 'POST') {
      posts++;
      active = active == 'favorite' ? null : 'favorite';
      return ResponseBody.fromString(
        jsonEncode({'active': active}),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }
    gets++;
    return ResponseBody.fromString(_detail(active: active), 200);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  tearDown(() => websitePageScriptRunner = null);

  test('§1087 TMOHentai hidden leg confirms, Dio untouched', () async {
    final List<bool> waits = [];
    websitePageScriptRunner =
        ({required pageUrl, required script, waitForLoad = false}) async {
          waits.add(waitForLoad);
          expect(pageUrl, contains(_slug));
          expect(script, contains('status-btn-group'));
          return jsonEncode({
            'outcome': 'posted',
            'status': 200,
            'active': 'favorite',
            'favoriteStatus': 'favorite',
          });
        };
    final adapter = _TmoAdapter();
    await tmoHentaiSetFavorite(
      Dio()..httpClientAdapter = adapter,
      _slug,
      favorite: true,
      hasSession: true,
      cookie: 'session=x',
    );
    expect(waits, [true]);
    expect(adapter.gets, 0);
    expect(adapter.posts, 0);
  });

  test('§1087 TMOHentai no-toggle hidden falls to Dio leg', () async {
    websitePageScriptRunner =
        ({required pageUrl, required script, waitForLoad = false}) async =>
            jsonEncode({'outcome': 'no-toggle', 'status': 0, 'active': null});
    final adapter = _TmoAdapter();
    await tmoHentaiSetFavorite(
      Dio()..httpClientAdapter = adapter,
      _slug,
      favorite: true,
      hasSession: true,
      cookie: 'session=x',
    );
    expect(adapter.active, 'favorite');
    expect(adapter.posts, 1);
  });

  test('§1087 TMOHentai unconfirmed hidden never double-toggles', () async {
    websitePageScriptRunner =
        ({required pageUrl, required script, waitForLoad = false}) async =>
            jsonEncode({
              'outcome': 'posted',
              'status': 200,
              'active': '__unparsed',
              'favoriteStatus': 'favorite',
            });
    final adapter = _TmoAdapter();
    await expectLater(
      tmoHentaiSetFavorite(
        Dio()..httpClientAdapter = adapter,
        _slug,
        favorite: true,
        hasSession: true,
        cookie: 'session=x',
      ),
      throwsA(isA<TmoHentaiException>()),
    );
    expect(adapter.gets, 0);
    expect(adapter.posts, 0);
  });

  test('§1087 TMOHentai guest never reaches hidden leg', () async {
    int calls = 0;
    websitePageScriptRunner =
        ({required pageUrl, required script, waitForLoad = false}) async {
          calls++;
          return '{}';
        };
    await expectLater(
      tmoHentaiSetFavorite(Dio(), _slug, favorite: true, hasSession: false),
      throwsA(isA<TmoHentaiException>()),
    );
    expect(calls, 0);
  });

  test('§1087 nhentai Dio string JSON confirms', () async {
    int calls = 0;
    websitePageScriptRunner =
        ({required pageUrl, required script, waitForLoad = false}) async {
          calls++;
          return '{}';
        };
    final Dio dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            handler.resolve(
              Response<dynamic>(
                requestOptions: options,
                statusCode: 200,
                data: jsonEncode({'favorited': true}),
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
      cookie: 'session=x; csrftoken=tok',
    );
    expect(calls, 0);
  });

  test('§1087 nhentai error envelope retries hidden leg', () async {
    int calls = 0;
    websitePageScriptRunner =
        ({required pageUrl, required script, waitForLoad = false}) async {
          calls++;
          if (calls == 1) return 'error:failed-javascript';
          return jsonEncode({
            'status': 200,
            'body': jsonEncode({'favorited': true}),
          });
        };
    final Dio dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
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
      cookie: 'session=x; csrftoken=tok',
    );
    expect(calls, 2);
  });
}
