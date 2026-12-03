import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/upload/upload.dart';
import 'package:flutter_test/flutter_test.dart';

Dio _capturingDio({
  required Map<String, String> fields,
  required List<String> files,
  required dynamic Function() respond,
}) {
  final Dio dio = Dio(BaseOptions(baseUrl: 'https://derpibooru.org'));
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        final FormData data = options.data as FormData;
        fields.addAll(Map.fromEntries(data.fields));
        files.addAll(data.files.map((e) => e.key));
        handler.resolve(respond() as Response<dynamic>);
      },
    ),
  );
  return dio;
}

UploadClient _client(Dio dio) => UploadClient(
  dio: dio,
  identity: const Identity(
    id: 1,
    host: 'https://derpibooru.org',
    username: 'okamiarata',
    headers: {'X-Philomena-Api-Key': 'test-api-key-123456'},
  ),
);

Response<dynamic> _ok(RequestOptions options) => Response(
  requestOptions: options,
  statusCode: 200,
  data: {
    'image': {'id': 123},
  },
);

void main() {
  test('parses tag text with underscores as spaces', () {
    expect(parsePhilomenaUploadTags('pinkie_pie safe  sunset   pinkie_pie'), [
      'pinkie pie',
      'safe',
      'sunset',
    ]);
    expect(parsePhilomenaUploadTags(''), <String>[]);
  });

  test('appends the rating tag only when missing', () {
    expect(philomenaUploadTagsWithRating(['oc', 'safe'], 'safe'), [
      'oc',
      'safe',
    ]);
    expect(philomenaUploadTagsWithRating(['oc', 'artist:me'], 'safe'), [
      'oc',
      'artist:me',
      'safe',
    ]);
    expect(philomenaUploadTagsWithRating(['oc', 'explicit'], 'safe'), [
      'oc',
      'explicit',
    ]);
  });

  test('validates files by type and size', () {
    expect(
      validatePhilomenaUploadFile(fileName: 'art.bmp', fileSize: 100),
      contains('does not accept'),
    );
    expect(
      validatePhilomenaUploadFile(
        fileName: 'art.png',
        fileSize: 101 * 1024 * 1024,
      ),
      contains('100 MB'),
    );
    expect(
      validatePhilomenaUploadFile(fileName: 'art.webm', fileSize: 100),
      isNull,
    );
  });

  test('validates tags need three including a rating tag', () {
    expect(validatePhilomenaUploadTags(['oc', 'safe']), contains('at least 3'));
    expect(
      validatePhilomenaUploadTags(['oc', 'artist:me', 'sunset']),
      contains('rating tag'),
    );
    expect(validatePhilomenaUploadTags(['oc', 'artist:me', 'safe']), isNull);
  });

  test('parses sources and caps them at fifteen', () {
    final List<String> sources = parsePhilomenaUploadSources(
      'https://a.example/1\nhttps://b.example/2, https://a.example/1',
    );
    expect(sources, ['https://a.example/1', 'https://b.example/2']);
    final List<String> many = parsePhilomenaUploadSources(
      List.generate(20, (i) => 'https://x.example/$i').join('\n'),
    );
    expect(many.length, philomenaUploadMaxSources);
  });

  test('reads Philomena error bodies', () {
    expect(
      philomenaUploadErrorMessage({
        'errors': {
          'tag_input': ['is too short'],
        },
      }, 400),
      'tag input is too short',
    );
    expect(
      philomenaUploadErrorMessage(null, 401),
      contains('rejected the API key'),
    );
    expect(philomenaUploadErrorMessage(null, 429), contains('5 seconds'));
  });

  test('posts the Philomena upload fields', () async {
    final Map<String, String> fields = {};
    final List<String> files = [];
    final Dio dio = _capturingDio(
      fields: fields,
      files: files,
      respond: () => _ok(RequestOptions(path: '/api/v1/json/images')),
    );
    final PhilomenaUploadResult result = await _client(dio).uploadPhilomena(
      file: MultipartFile.fromBytes([1, 2, 3], filename: 'art.png'),
      tags: ['oc', 'artist:me', 'safe'],
      description: 'my art',
      sources: ['https://example.com/art'],
    );
    expect(result.imageId, 123);
    expect(result.url.toString(), 'https://derpibooru.org/images/123');
    expect(fields['key'], 'test-api-key-123456');
    expect(fields['image[tag_input]'], 'oc, artist:me, safe');
    expect(fields['image[description]'], 'my art');
    expect(fields['image[anonymous]'], 'false');
    expect(fields['image[sources][0][source]'], 'https://example.com/art');
    expect(files, ['image[image]']);
  });

  test('surfaces Philomena validation errors', () async {
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://derpibooru.org'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) => handler.reject(
          DioException(
            requestOptions: options,
            response: Response(
              requestOptions: options,
              statusCode: 400,
              data: {
                'errors': {
                  'image': ['is missing'],
                },
              },
            ),
            type: DioExceptionType.badResponse,
          ),
        ),
      ),
    );
    expect(
      () => _client(dio).uploadPhilomena(
        file: MultipartFile.fromBytes([1], filename: 'art.png'),
        tags: ['oc', 'artist:me', 'safe'],
      ),
      throwsA(
        isA<PhilomenaUploadException>().having(
          (e) => e.message,
          'message',
          'image is missing',
        ),
      ),
    );
  });

  test('refuses non-Philomena hosts and missing API keys', () async {
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://e621.net'));
    final UploadClient e621 = UploadClient(
      dio: dio,
      identity: const Identity(
        id: 2,
        host: 'https://e621.net',
        username: 'someone',
        headers: null,
      ),
    );
    expect(
      () => e621.uploadPhilomena(
        file: MultipartFile.fromBytes([1], filename: 'art.png'),
        tags: ['oc', 'artist:me', 'safe'],
      ),
      throwsUnsupportedError,
    );
    final UploadClient noKey = UploadClient(
      dio: dio,
      identity: const Identity(
        id: 3,
        host: 'https://derpibooru.org',
        username: 'someone',
        headers: null,
      ),
    );
    expect(
      () => noKey.uploadPhilomena(
        file: MultipartFile.fromBytes([1], filename: 'art.png'),
        tags: ['oc', 'artist:me', 'safe'],
      ),
      throwsA(isA<PhilomenaUploadException>()),
    );
  });
}
