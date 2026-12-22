import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/files/files.dart';
import 'package:flutter_test/flutter_test.dart';

/// §914 (Okami 2026-12-22 00:58 CST, §901 desktop:
/// «Toonkotsu muestra esto» — Home titles/authors loaded,
/// every cover a warning tile). The ToonKotsu image host
/// serves AVIF bytes for every cover/page behind `.jpg`
/// URLs (HAR toonkotsu-home cover legs are `image/avif`;
/// verified live guest: Referer+any UA 200 `ftypavif`,
/// `.webp`/`.png`/`?format=` variants all the same AVIF)
/// and Flutter's codec cannot decode AVIF, so tiles
/// downloaded fine and warned at decode. DioFileService
/// now transcodes AVIF to PNG for the cache (libavif via
/// flutter_avif, prebuilt for Android/Windows/Linux).
void main() {
  // Minimal AVIF magic: ftyp box + avif brand.
  final Uint8List avifBytes = Uint8List.fromList([
    0, 0, 0, 24, //
    ...'ftyp'.codeUnits,
    ...'avif'.codeUnits,
    ...List.filled(32, 7),
  ]);
  final Uint8List pngBytes = Uint8List.fromList([
    137, 80, 78, 71, 13, 10, 26, 10, //
    ...List.filled(32, 9),
  ]);

  group('§914 AVIF detection', () {
    test('magic brands, not the extension', () {
      expect(DioFileService.isAvifBytes(avifBytes), isTrue);
      for (final String brand in ['avis', 'mif1', 'mif2', 'msf1']) {
        final Uint8List bytes = Uint8List.fromList([
          0, 0, 0, 24, //
          ...'ftyp'.codeUnits,
          ...brand.codeUnits,
        ]);
        expect(DioFileService.isAvifBytes(bytes), isTrue, reason: brand);
      }
      // JPEG magic and a non-AVIF ftyp brand are not AVIF.
      expect(
        DioFileService.isAvifBytes([255, 216, 255, 224, 0, 16, 74, 70]),
        isFalse,
      );
      final Uint8List mp4 = Uint8List.fromList([
        0, 0, 0, 24, //
        ...'ftyp'.codeUnits,
        ...'isom'.codeUnits,
      ]);
      expect(DioFileService.isAvifBytes(mp4), isFalse);
      expect(DioFileService.isAvifBytes([1, 2, 3]), isFalse);
    });

    test('buffer-and-check only where AVIF is expected', () {
      // ToonKotsu covers hide behind .jpg names.
      expect(
        DioFileService.shouldTranscodeAvif(
          'https://img.toonkotsu.com/api/cover/w6s20fpjq/abc.jpg?s=512',
          'image/jpeg',
        ),
        isTrue,
      );
      expect(
        DioFileService.shouldTranscodeAvif(
          'https://img.toonkotsu.com/api/page/x/data/0',
          null,
        ),
        isTrue,
      );
      // An honest AVIF answer anywhere, and .avif URLs.
      expect(
        DioFileService.shouldTranscodeAvif(
          'https://cdn.example.com/cover.jpg',
          'image/avif',
        ),
        isTrue,
      );
      expect(
        DioFileService.shouldTranscodeAvif(
          'https://cdn.example.com/cover.avif',
          null,
        ),
        isTrue,
      );
      // Ordinary images keep streaming untouched.
      expect(
        DioFileService.shouldTranscodeAvif(
          'https://art.ngfiles.com/images/1/1_x.webp',
          'image/webp',
        ),
        isFalse,
      );
      expect(
        DioFileService.shouldTranscodeAvif(
          'https://cdn.example.com/cover.jpg',
          'image/jpeg',
        ),
        isFalse,
      );
    });
  });

  group('§914 cache transcode wiring', () {
    late HttpServer server;
    late Dio dio;

    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:${server.port}'));
    });

    tearDown(() async {
      dio.close();
      await server.close(force: true);
    });

    String url(String path) => 'http://127.0.0.1:${server.port}$path';

    void serve(Uint8List bytes, ContentType type) {
      server.listen((request) {
        request.response
          ..statusCode = 200
          ..headers.contentType = type
          ..headers.contentLength = bytes.length
          ..headers.set(HttpHeaders.etagHeader, '"cover1"')
          ..add(bytes)
          ..close();
      });
    }

    test('AVIF answer lands in the cache as PNG', () async {
      serve(avifBytes, ContentType('image', 'avif'));
      Uint8List? seen;
      final response = await DioFileService(
        dio,
        avifTranscoder: (bytes) async {
          seen = bytes;
          return pngBytes;
        },
      ).get(url('/api/cover/w6s20fpjq/abc.jpg?s=512'));

      expect(seen, avifBytes);
      expect(response.statusCode, 200);
      expect(response.fileExtension, '.png');
      expect(response.contentLength, pngBytes.length);
      expect(response.eTag, '"cover1"');
      expect(
        await response.content.expand((chunk) => chunk).toList(),
        pngBytes,
      );
    });

    test('failed decode passes the original bytes through', () async {
      serve(avifBytes, ContentType('image', 'avif'));
      final response = await DioFileService(
        dio,
        avifTranscoder: (bytes) async => null,
      ).get(url('/cover.jpg'));

      expect(response.fileExtension, '.avif');
      expect(
        await response.content.expand((chunk) => chunk).toList(),
        avifBytes,
      );
    });

    test('non-AVIF images never reach the transcoder', () async {
      final Uint8List jpeg = Uint8List.fromList([255, 216, 255, 224, 1, 2]);
      serve(jpeg, ContentType('image', 'jpeg'));
      bool called = false;
      final response = await DioFileService(
        dio,
        avifTranscoder: (bytes) async {
          called = true;
          return pngBytes;
        },
      ).get(url('/cover.jpg'));

      expect(called, isFalse);
      expect(response.fileExtension, '.jpg');
      expect(await response.content.expand((chunk) => chunk).toList(), jpeg);
    });

    test('libavif plugin is a declared dependency', () {
      final String pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('flutter_avif:'));
      final String service = File(
        'lib/files/data/service.dart',
      ).readAsStringSync();
      expect(service, contains('decodeAvif'));
      expect(service, contains('_maybeTranscodeAvif'));
    });
  });
}
