import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/upload/upload.dart';
import 'package:flutter_test/flutter_test.dart';

Dio _capturingDio({
  required Map<String, String> fields,
  required List<String> files,
  required dynamic Function() respond,
  String baseUrl = 'https://derpibooru.org',
}) {
  final Dio dio = Dio(BaseOptions(baseUrl: baseUrl));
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

  test('parses Danbooru tags keeping underscores', () {
    expect(parseDanbooruUploadTags('pinkie_pie safe  sunset   pinkie_pie'), [
      'pinkie_pie',
      'safe',
      'sunset',
    ]);
    expect(parseDanbooruUploadTags(''), <String>[]);
  });

  test('maps the rating picker to Danbooru rating letters', () {
    expect(danbooruRatingLetter('safe'), 's');
    expect(danbooruRatingLetter('suggestive'), 'q');
    expect(danbooruRatingLetter('questionable'), 'q');
    expect(danbooruRatingLetter('explicit'), 'e');
    expect(danbooruRatingLetter('anything-else'), 's');
  });

  test('strips Philomena rating words from Danbooru tags', () {
    expect(
      danbooruUploadTagsWithoutRating(['oc', 'safe', 'explicit', 'artist:me']),
      ['oc', 'artist:me'],
    );
  });

  test('validates Danbooru files by type and per-type size', () {
    expect(
      validateDanbooruUploadFile(fileName: 'art.svg', fileSize: 100),
      contains('do not accept'),
    );
    expect(
      validateDanbooruUploadFile(fileName: 'art.mp4', fileSize: 100),
      isNull,
    );
    expect(
      validateDanbooruUploadFile(
        fileName: 'art.gif',
        fileSize: 21 * 1024 * 1024,
      ),
      contains('20 MB'),
    );
    expect(
      validateDanbooruUploadFile(
        fileName: 'art.gif',
        fileSize: 10 * 1024 * 1024,
      ),
      isNull,
    );
    expect(
      validateDanbooruUploadFile(
        fileName: 'art.png',
        fileSize: 101 * 1024 * 1024,
      ),
      contains('100 MB'),
    );
    expect(
      validateDanbooruUploadFile(
        fileName: 'art.apng',
        fileSize: 21 * 1024 * 1024,
      ),
      contains('20 MB'),
    );
  });

  test('validates Danbooru tags need at least one', () {
    expect(validateDanbooruUploadTags([]), contains('at least 1'));
    expect(validateDanbooruUploadTags(['oc']), isNull);
  });

  test('reads Danbooru error bodies', () {
    expect(
      danbooruUploadErrorMessage(null, 401),
      contains('rejected the API key'),
    );
    expect(
      danbooruUploadErrorMessage(null, 403),
      contains('not allowed to upload'),
    );
    expect(danbooruUploadErrorMessage(null, 429), contains('rate-limiting'));
    expect(
      danbooruUploadErrorMessage({
        'success': false,
        'reason': 'duplicate',
        'location': '/posts/999',
      }, 412),
      contains('already uploaded'),
    );
    expect(
      danbooruUploadErrorMessage({
        'success': false,
        'reason': 'Tag oc does not exist',
      }, 422),
      'Tag oc does not exist',
    );
    expect(
      danbooruUploadErrorMessage({
        'success': false,
        'message': 'Slow down, upload only once per minute',
      }, 422),
      contains('once per minute'),
    );
    expect(
      danbooruUploadErrorMessage({'success': false}, 422),
      contains('one post per minute'),
    );
  });

  UploadClient danbooruClient(Dio dio) => UploadClient(
    dio: dio,
    identity: Identity(
      id: 2,
      host: 'https://e621.net',
      username: 'okamiarata',
      headers: {
        HttpHeaders.authorizationHeader: encodeBasicAuth(
          'okamiarata',
          'test-api-key-123456',
        ),
      },
    ),
  );

  test('posts the Danbooru upload fields', () async {
    final Map<String, String> fields = {};
    final List<String> files = [];
    final Dio dio = _capturingDio(
      baseUrl: 'https://e621.net',
      fields: fields,
      files: files,
      respond: () => Response(
        requestOptions: RequestOptions(path: '/uploads.json'),
        statusCode: 200,
        data: {'success': true, 'location': '/posts/12345', 'post_id': 12345},
      ),
    );
    final DanbooruUploadResult result = await danbooruClient(dio)
        .uploadDanbooru(
          file: MultipartFile.fromBytes([1, 2, 3], filename: 'art.png'),
          tags: ['oc', 'artist:me'],
          rating: 'q',
          description: 'my art',
          sources: List.generate(11, (i) => 'https://example.com/$i'),
        );
    expect(result.postId, 12345);
    expect(result.url.toString(), 'https://e621.net/posts/12345');
    expect(fields['login'], 'okamiarata');
    expect(fields['api_key'], 'test-api-key-123456');
    expect(fields['upload[tag_string]'], 'oc artist:me');
    expect(fields['upload[rating]'], 'q');
    expect(fields['upload[description]'], 'my art');
    expect(fields['upload[parent_id]'], '');
    expect(
      fields['upload[source]']!.split('%0A'),
      List.generate(10, (i) => 'https://example.com/$i'),
    );
    expect(files, ['upload[file]']);
  });

  test('surfaces Danbooru validation errors', () async {
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://e621.net'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) => handler.reject(
          DioException(
            requestOptions: options,
            response: Response(
              requestOptions: options,
              statusCode: 422,
              data: {'success': false, 'reason': 'Tag oc does not exist'},
            ),
            type: DioExceptionType.badResponse,
          ),
        ),
      ),
    );
    expect(
      () => danbooruClient(dio).uploadDanbooru(
        file: MultipartFile.fromBytes([1], filename: 'art.png'),
        tags: ['oc'],
        rating: 's',
      ),
      throwsA(
        isA<DanbooruUploadException>().having(
          (e) => e.message,
          'message',
          'Tag oc does not exist',
        ),
      ),
    );
  });

  test('reports a Danbooru duplicate with the original post link', () async {
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://e621.net'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) => handler.reject(
          DioException(
            requestOptions: options,
            response: Response(
              requestOptions: options,
              statusCode: 412,
              data: {
                'success': false,
                'reason': 'duplicate',
                'location': '/posts/999',
                'post_id': 999,
              },
            ),
            type: DioExceptionType.badResponse,
          ),
        ),
      ),
    );
    expect(
      () => danbooruClient(dio).uploadDanbooru(
        file: MultipartFile.fromBytes([1], filename: 'art.png'),
        tags: ['oc'],
        rating: 's',
      ),
      throwsA(
        isA<DanbooruUploadException>()
            .having((e) => e.message, 'message', contains('already uploaded'))
            .having(
              (e) => e.duplicateUrl.toString(),
              'duplicateUrl',
              'https://e621.net/posts/999',
            ),
      ),
    );
  });

  test('refuses non-Danbooru hosts and missing credentials', () async {
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://derpibooru.org'));
    final UploadClient derpibooru = UploadClient(
      dio: dio,
      identity: const Identity(
        id: 4,
        host: 'https://derpibooru.org',
        username: 'someone',
        headers: {'X-Philomena-Api-Key': 'test-api-key-123456'},
      ),
    );
    expect(
      () => derpibooru.uploadDanbooru(
        file: MultipartFile.fromBytes([1], filename: 'art.png'),
        tags: ['oc'],
        rating: 's',
      ),
      throwsUnsupportedError,
    );
    final UploadClient noKey = UploadClient(
      dio: dio,
      identity: const Identity(
        id: 5,
        host: 'https://e621.net',
        username: 'someone',
        headers: null,
      ),
    );
    expect(
      () => noKey.uploadDanbooru(
        file: MultipartFile.fromBytes([1], filename: 'art.png'),
        tags: ['oc'],
        rating: 's',
      ),
      throwsA(isA<DanbooruUploadException>()),
    );
  });
}
