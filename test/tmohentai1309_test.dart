import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

const _cards =
    '<html><head><meta property="og:title" content="TMOHentai"></head>'
    '<body><a href="/library/comic/1/wolf" title="Wolf">'
    '<img src="https://tmohentai.app/u/w.jpg" alt="Wolf"></a></body></html>';

void main() {
  tearDown(() {
    websiteDocumentReader = null;
    websitePageScriptRunner = null;
  });

  test('§1309 caller bounds cover readiness + script deadline', () {
    // Desktop readiness polls ~30 s past the wall
    // before the script starts (§1306); read script
    // deadline 22 s, nav 14 s + 15 s fetch.
    expect(tmoHentaiRunnerTimeout.inSeconds, greaterThanOrEqualTo(30 + 22));
    expect(
      tmoHentaiFavoritesNavTimeout.inSeconds,
      greaterThanOrEqualTo(30 + 14 + 15),
    );
    expect(tmoHentaiLikeRunnerTimeout.inSeconds, greaterThan(30));
    expect(tmoHentaiReaderTimeout.inSeconds, greaterThan(0));
    final source = File('lib/post/data/tmohentai.dart').readAsStringSync();
    expect(source, isNot(contains('timeout(const Duration(seconds: 25))')));
    expect(source, contains('.timeout(tmoHentaiReaderTimeout)'));
    expect(source, contains('.timeout(tmoHentaiRunnerTimeout)'));
    expect(source, contains('.timeout(tmoHentaiFavoritesNavTimeout)'));
    expect(source, contains('.timeout(tmoHentaiLikeRunnerTimeout)'));
  });

  test('§1309/§1310 favorites perfil tab, dead /favoritos never burned', () async {
    final dioPaths = <String>[];
    var runnerCalls = 0;
    websitePageScriptRunner =
        ({
          required pageUrl,
          required script,
          waitForLoad = false,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          runnerCalls++;
          expect(script, tmoHentaiReadScript);
          return jsonEncode({'outcome': 'ok', 'html': _cards});
        };
    final dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (o, h) {
            dioPaths.add(o.path);
            h.reject(
              DioException(
                requestOptions: o,
                response: Response(requestOptions: o, statusCode: 404),
              ),
            );
          },
        ),
      );
    final posts = await tmoHentaiSearch(
      dio,
      tags: 'fav:me',
      sessionHeaders: const {'cookie': 'session=abc'},
    );
    expect(posts.single.isFavorited, isTrue);
    expect(runnerCalls, greaterThanOrEqualTo(1));
    expect(dioPaths.where((p) => p.contains('/favoritos')), isEmpty);
    expect(dioPaths.any((p) => p.contains('perfil')), isTrue);
  });
}
