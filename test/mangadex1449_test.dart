import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1449 (Okami 2027-01-02 09:57 CST, Android build
/// §1433–§1445): signed-in MangaDex home (avatar +
/// bell) but Confirm stayed opaque again after §1403.
/// The generic probe shipped the whole SPA body and
/// the proof vetoed on any guest text in it; the token
/// scan only knew exact auth._token spellings.
void main() {
  String jwt() {
    String part(Object value) =>
        base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
    return '${part({'alg': 'none'})}.${part({'sub': 'user-1'})}'
        '.signature-0123456789';
  }

  final String token = jwt();

  test('§1449 header probe + unknown JWT key lights Confirm', () {
    expect(mangaDexCaptureProbeScript, contains('header, nav'));
    expect(mangaDexCaptureProbeScript, isNot(contains('body.innerText')));
    expect(mangaDexStorageHasToken({'md.auth.session': token}), isTrue);
    expect(
      mangaDexStorageHasToken({'md.auth.session': 'guest-session-id-0123'}),
      isFalse,
    );
    expect(
      customHostCaptureSessionReady(
        cookies: const {},
        // Header-only page: avatar label, no guest prompt,
        // even though a body title could say «sign in».
        pageHtml:
            'okamiarata fluffyhoofs-hrefs: '
            'https://mangadex.org/my/profile',
        pageUrl: 'https://mangadex.org/',
        webStorage: {'md.auth.session': 'Bearer $token'},
        host: 'https://mangadex.org',
      ),
      isTrue,
    );
    // Guest header still vetoes a leftover token.
    expect(
      customHostCaptureSessionReady(
        cookies: const {},
        pageHtml: 'Sign In Register fluffyhoofs-hrefs: https://mangadex.org/',
        pageUrl: 'https://mangadex.org/',
        webStorage: {'auth._token.local': token},
        host: 'https://mangadex.org',
      ),
      isFalse,
    );
    expect(mangaDexCaptureToken({'auth._refresh_token.local': token}), isNull);
    expect(
      mangaDexCaptureToken({
        'auth._token.local': jsonEncode({'access_token': token}),
      }),
      token,
    );
  });

  test('§1449 /user/me proof lights only a named user', () async {
    Dio fake(int status, Object? body) {
      final Dio dio = Dio();
      dio.httpClientAdapter = _FakeAdapter(status, body);
      return dio;
    }

    expect(
      await mangaDexSessionAuthenticated(
        {'auth._token.local': token},
        dio: fake(200, {
          'data': {
            'id': 'user-1',
            'attributes': {'username': 'okamiarata'},
          },
        }),
      ),
      isTrue,
    );
    expect(
      await mangaDexSessionAuthenticated({
        'auth._token.local': token,
      }, dio: fake(401, {'result': 'error'})),
      isFalse,
    );
    expect(
      await mangaDexSessionAuthenticated(const {}, dio: fake(200, {})),
      isFalse,
    );
  });

  test('§1449 mobile + desktop capture use the small probe', () {
    final String mobile = File(
      'lib/account/widget/cookie.dart',
    ).readAsStringSync();
    final String desktop = File(
      'lib/identity/widget/desktop_session.dart',
    ).readAsStringSync();
    expect(mobile, contains('mangaDexCaptureProbeScript'));
    expect(mobile, contains('mangaDexSessionAuthenticated(_webStorage)'));
    expect(desktop, contains('mangaDexCaptureProbeScript'));
    expect(desktop, contains('mangaDexSessionAuthenticated(_webStorage)'));
  });
}

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.status, this.body);

  final int status;
  final Object? body;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    expect(options.path, contains('/user/me'));
    expect(options.headers['Authorization'], startsWith('Bearer '));
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
