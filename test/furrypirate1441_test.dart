import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

// §1441 (Okami 2027-01-02 01:52 CST): Furry Pirate
// Radio did not play. Its extensionless Icecast mount
// on 443 did not look like a direct stream, so the
// resolver GET it as plain text and waited on the
// endless audio body before playback could start.
void main() {
  test(
    'extensionless audio mount verdicts from headers, body untouched',
    () async {
      final StreamController<Uint8List> endless = StreamController<Uint8List>();
      final Dio dio = Dio()
        ..httpClientAdapter = _Adapter(
          (_) => ResponseBody(
            endless.stream,
            200,
            headers: {
              Headers.contentTypeHeader: ['audio/mpeg'],
            },
          ),
        );
      const String mount = 'https://icecast.bungles.net/furry_pirate_radio';
      expect(radioUrlLooksLikeDirectStream(mount), isFalse);
      final String? resolved = await resolveRadioStreamUrl(
        mount,
        dio: dio,
      ).timeout(const Duration(seconds: 5));
      expect(resolved, mount);
      await endless.close();
    },
  );

  test('station page and playlist still resolve bounded', () async {
    final Dio page = Dio()
      ..httpClientAdapter = _Adapter(
        (_) => ResponseBody.fromString(
          '<audio src="https://stream.example.net/live"></audio>',
          200,
          headers: {
            Headers.contentTypeHeader: ['text/html'],
          },
        ),
      );
    expect(
      await resolveRadioStreamUrl('https://example.net/station', dio: page),
      'https://stream.example.net/live',
    );
    final Dio playlist = Dio()
      ..httpClientAdapter = _Adapter(
        (_) => ResponseBody.fromString(
          '#EXTM3U\nhttps://stream.example.net/mount\n',
          200,
          headers: {
            Headers.contentTypeHeader: ['audio/x-mpegurl'],
          },
        ),
      );
    expect(
      await resolveRadioStreamUrl(
        'https://example.net/station.m3u',
        dio: playlist,
      ),
      'https://stream.example.net/mount',
    );
  });
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => handler(options);

  @override
  void close({bool force = false}) {}
}
