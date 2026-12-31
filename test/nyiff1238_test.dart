import 'package:dio/dio.dart';
import 'package:e1547/files/files.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1238 Nyiff media Referer only, sin UA navegador ni cookie', () {
    for (final String url in [
      'https://nyiff.net/content/13472/t/1.webp',
      'https://nyiff.net/content/13472/1.webp',
      'https://www.nyiff.net/content/13472/t/2.webp',
    ]) {
      final Map<String, String>? h = mediaHttpHeaders(url);
      expect(h?['Referer'], 'https://nyiff.net/', reason: url);
      expect(h?.containsKey('User-Agent'), isFalse, reason: url);
      expect(h?.containsKey('Cookie'), isFalse, reason: url);
    }
    expect(mediaHttpHeaders('https://notnyiff.net/content/1/t/1.webp'), isNull);
  });

  test('§1238 log: transporte sin UA heredado y outcome final nombrado', () {
    final Dio dio = Dio(
      BaseOptions(
        headers: {
          'User-Agent': 'browser',
          'Cookie': 'session',
          'Authorization': 'Basic x',
          'Accept': 'image/*',
        },
      ),
    );
    const String url = 'https://nyiff.net/content/1/t/1.webp';
    final Dio media = DioFileService.refererOnlyMediaDio(dio, url);
    expect(media.options.headers.containsKey('User-Agent'), isFalse);
    expect(media.options.headers.containsKey('Cookie'), isFalse);
    expect(media.options.headers.containsKey('Authorization'), isFalse);
    expect(media.options.headers['Accept'], 'image/*');
    expect(
      DioFileService.refererOnlyMediaHeaders(url, {
        'Referer': 'https://nyiff.net/',
        'User-Agent': 'browser',
      }),
      {'Referer': 'https://nyiff.net/'},
    );
    expect(
      DioFileService.nyiffMediaOutcomeLog(url, status: 403, attempt: 2),
      {
        'outcome': 'error',
        'host': 'nyiff.net',
        'status': 403,
        'attempt': 2,
        'html_for_image': false,
      },
    );
    expect(
      DioFileService.nyiffMediaOutcomeLog(
        'https://example.com/a.webp',
        status: 403,
        attempt: 0,
      ),
      isNull,
    );
  });
}
