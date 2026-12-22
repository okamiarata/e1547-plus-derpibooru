import 'package:dio/dio.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §905 (Okami 2026-12-22 00:28 CST, Manage follows
/// on §901): «Picarto did not name your account with
/// the saved session» while Signed in — the saved
/// name is the display name with a space, so the
/// §899 channel-detail fallback skipped itself.
void main() {
  const StreamingSource signed = StreamingSource(
    name: 'Okami Arata',
    kind: StreamingSourceKind.picarto,
    baseUrl: 'https://picarto.tv',
    secret: 'session=abc',
    authKind: 'web',
  );

  test('§905 candidates include the spaceless channel name', () {
    expect(picartoAccountNameCandidates(signed), ['Okami Arata', 'OkamiArata']);
    const StreamingSource withUser = StreamingSource(
      name: 'Okami Arata',
      kind: StreamingSourceKind.picarto,
      baseUrl: 'https://picarto.tv',
      username: 'okamiarata',
      secret: 'session=abc',
      authKind: 'web',
    );
    // Username first; the spaceless duplicate folds.
    expect(picartoAccountNameCandidates(withUser), [
      'okamiarata',
      'Okami Arata',
    ]);
    const StreamingSource preset = StreamingSource(
      name: 'Picarto',
      kind: StreamingSourceKind.picarto,
      baseUrl: 'https://picarto.tv',
    );
    expect(picartoAccountNameCandidates(preset), isEmpty);
  });

  test('§905 Manage follows resolves the id past the spaced name', () async {
    final List<String> asked = [];
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          asked.add(options.path);
          final bool isMe = options.path.contains('ptvapi');
          final bool spaceless = options.path.endsWith('OkamiArata');
          handler.resolve(
            Response<Object?>(
              requestOptions: options,
              statusCode: 200,
              data: isMe
                  ? {
                      'errors': [
                        {'message': 'Unauthenticated.'},
                      ],
                      'data': {'me': null},
                    }
                  : spaceless
                  ? {
                      'channel': {'id': 713129, 'name': 'OkamiArata'},
                    }
                  : {'channel': null},
            ),
          );
        },
      ),
    );
    expect(await fetchPicartoUserId(signed, dio: dio), '713129');
    expect(asked.last, endsWith('/api/channel/detail/OkamiArata'));
  });

  test('§905 a different channel never names the account', () async {
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.resolve(
            Response<Object?>(
              requestOptions: options,
              statusCode: 200,
              data: options.path.contains('ptvapi')
                  ? {
                      'data': {'me': null},
                    }
                  : {
                      'channel': {'id': 1, 'name': 'SomeoneElse'},
                    },
            ),
          );
        },
      ),
    );
    await expectLater(
      fetchPicartoUserId(signed, dio: dio),
      throwsA(isA<StateError>()),
    );
  });

  test('§905 reconnect hint names the one token capture', () {
    expect(picartoReconnectHint(signed), contains('once'));
    expect(picartoReconnectHint(signed), contains('token'));
    const StreamingSource withBearer = StreamingSource(
      name: 'Okami Arata',
      kind: StreamingSourceKind.picarto,
      baseUrl: 'https://picarto.tv',
      secret: 'session=abc; __fluffy_bearer=tok',
      authKind: 'web',
    );
    expect(picartoSessionHasBearer(withBearer), isTrue);
    expect(picartoReconnectHint(withBearer), isNot(contains('once')));
  });
}
