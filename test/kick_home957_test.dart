import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:e1547/shared/data/website_document.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

class _Fake implements HttpClientAdapter {
  _Fake(this.handler);
  final ResponseBody Function() handler;
  int calls = 0;
  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<List<int>>? s,
    Future<void>? c,
  ) async {
    calls++;
    return handler();
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object? b, {int status = 200}) => ResponseBody.fromString(
  jsonEncode(b),
  status,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

void main() {
  tearDown(() => websiteJsonFetcher = null);
  const source = StreamingSource(
    name: 'Kick957',
    kind: StreamingSourceKind.kick,
    baseUrl: 'https://kick.com/browse',
    secret: 'session=x',
  );
  test(
    '§957 loaded then 403 serves last good Home, Spanish error without HAR',
    () async {
      websiteJsonFetcher =
          ({required pageUrl, required url, headers = const {}}) async =>
              throw UnsupportedError('403');
      bool ok = true;
      final fake = _Fake(
        () => ok
            ? _json({
                'data': [
                  {'slug': 'canal', 'username': 'canal', 'title': 'Vivo'},
                ],
              })
            : _json({'error': 'bot'}, status: 403),
      );
      final dio = Dio()..httpClientAdapter = fake;
      final first = await browseStreamingSource(source, dio: dio);
      expect(first.single.author, 'canal');
      ok = false;
      final second = await browseStreamingSource(source, dio: dio);
      expect(second.single.author, 'canal');
      final callsAfterRefusal = fake.calls;
      final third = await browseStreamingSource(source, dio: dio);
      expect(third.single.author, 'canal');
      expect(fake.calls, callsAfterRefusal, reason: 'cooldown no hammer');
    },
  );
  test('§957 no cache: honest Spanish, never asks supplied HAR', () async {
    websiteJsonFetcher =
        ({required pageUrl, required url, headers = const {}}) async =>
            throw UnsupportedError('403');
    const fresh = StreamingSource(
      name: 'Kick957fresh',
      kind: StreamingSourceKind.kick,
      baseUrl: 'https://kick.com/browse',
      secret: 'session=y',
    );
    final fake = _Fake(() => _json({'error': 'bot'}, status: 403));
    await expectLater(
      browseStreamingSource(fresh, dio: Dio()..httpClientAdapter = fake),
      throwsA(
        predicate(
          (Object e) =>
              '$e'.contains('no dejó cargar') && !'$e'.contains('HAR'),
        ),
      ),
    );
  });
}
