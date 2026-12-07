import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// Parser and service tests for the FurryAPI random photo.
/// The service is driven by a fake fetcher: no test ever
/// touches the real api.furry.ist.
void main() {
  group('parseFurryIstRandomImage', () {
    test('parses the documented large answer', () {
      final FurryIstRandomImage image = parseFurryIstRandomImage({
        'url': 'https://api.furry.ist/large/00001055.webp',
        'type': 'large',
        'filename': '00001055.webp',
      });
      expect(image.url, 'https://api.furry.ist/large/00001055.webp');
      expect(image.type, 'large');
      expect(image.filename, '00001055.webp');
    });

    test('parses the documented box answer', () {
      final FurryIstRandomImage image = parseFurryIstRandomImage({
        'url': 'https://api.furry.ist/box/00002200.webp',
        'type': 'box',
        'filename': '00002200.webp',
      });
      expect(image.type, 'box');
      expect(image.filename, '00002200.webp');
    });

    test('rejects a non-object answer with the exact problem', () {
      expect(
        () => parseFurryIstRandomImage('nope'),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('instead of a JSON object'),
          ),
        ),
      );
    });

    test('rejects a missing url', () {
      expect(
        () => parseFurryIstRandomImage({
          'type': 'large',
          'filename': '00001055.webp',
        }),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('no photo url'),
          ),
        ),
      );
    });

    test('rejects an unknown type', () {
      expect(
        () => parseFurryIstRandomImage({
          'url': 'https://api.furry.ist/large/00001055.webp',
          'type': 'square',
          'filename': '00001055.webp',
        }),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('unknown photo type'),
          ),
        ),
      );
    });

    test('rejects a missing filename', () {
      expect(
        () => parseFurryIstRandomImage({
          'url': 'https://api.furry.ist/large/00001055.webp',
          'type': 'large',
        }),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('no photo filename'),
          ),
        ),
      );
    });
  });

  group('furryIstModeForSize', () {
    test('landscape asks for large, portrait for box', () {
      expect(furryIstModeForSize(800, 400), 'large');
      expect(furryIstModeForSize(400, 800), 'box');
      expect(furryIstModeForSize(500, 500), 'large');
    });
  });

  group('FurryIstRandomImageService', () {
    test('requests format=json with the explicit mode', () async {
      Uri? requested;
      final FurryIstRandomImageService service = FurryIstRandomImageService(
        fetcher: (uri) async {
          requested = uri;
          return (
            statusCode: 200,
            data: {
              'url': 'https://api.furry.ist/box/00002200.webp',
              'type': 'box',
              'filename': '00002200.webp',
            },
          );
        },
      );
      final FurryIstRandomImage image = await service.randomImage('box');
      expect(
        requested.toString(),
        'https://api.furry.ist/furry-img/?format=json&mode=box',
      );
      expect(image.filename, '00002200.webp');
    });

    test('reports the exact HTTP failure', () async {
      final FurryIstRandomImageService service = FurryIstRandomImageService(
        fetcher: (uri) async => (statusCode: 503, data: 'down for now'),
      );
      await expectLater(
        service.randomImage('large'),
        throwsA(
          isA<FurryIstException>()
              .having((error) => error.statusCode, 'statusCode', 503)
              .having(
                (error) => error.message,
                'message',
                'FurryAPI request failed (HTTP 503): down for now',
              ),
        ),
      );
    });

    test('reports the exact transport failure', () async {
      final FurryIstRandomImageService service = FurryIstRandomImageService(
        fetcher: (uri) async => throw DioException(
          requestOptions: RequestOptions(path: uri.toString()),
          message: 'connection refused',
        ),
      );
      await expectLater(
        service.randomImage('large'),
        throwsA(
          isA<FurryIstException>().having(
            (error) => error.message,
            'message',
            'FurryAPI request failed: connection refused',
          ),
        ),
      );
    });

    test('a malformed 200 answer surfaces the parse problem', () async {
      final FurryIstRandomImageService service = FurryIstRandomImageService(
        fetcher: (uri) async => (statusCode: 200, data: {'ok': false}),
      );
      await expectLater(
        service.randomImage('large'),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
