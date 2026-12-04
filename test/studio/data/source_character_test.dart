import 'package:dio/dio.dart';
import 'package:e1547/studio/data/source_character.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter_test/flutter_test.dart';

/// The source-character search ([searchSourceCharacters]): both
/// sources return character tags only, short queries never hit
/// the network, and an unreachable source throws a friendly
/// error instead of an empty list.
///
/// No live reads: every response comes from a fake Dio that
/// answers from canned tag JSON by request path.
void main() {
  /// A Dio that answers the two tag-search paths from canned
  /// data and records every request's query parameters. [status]
  /// makes every answer fail like a real fetch.
  ({Dio dio, int Function() requests, List<Map<String, dynamic>> queries})
  fakeTagDio({
    List<Map<String, dynamic>> philomenaTags = const [],
    List<Map<String, dynamic>> e621Tags = const [],
    int status = 200,
  }) {
    int count = 0;
    final List<Map<String, dynamic>> queries = [];
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          count++;
          queries.add(Map<String, dynamic>.from(options.queryParameters));
          if (status >= 400) {
            handler.reject(
              DioException(
                requestOptions: options,
                response: Response(requestOptions: options, statusCode: status),
                type: DioExceptionType.badResponse,
              ),
            );
            return;
          }
          if (options.path == '/api/v1/json/search/tags') {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {'tags': philomenaTags},
              ),
            );
            return;
          }
          if (options.path == '/tags.json') {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: e621Tags,
              ),
            );
            return;
          }
          handler.reject(
            DioException(
              requestOptions: options,
              response: Response(requestOptions: options, statusCode: 404),
              type: DioExceptionType.badResponse,
            ),
          );
        },
      ),
    );
    return (dio: dio, requests: () => count, queries: queries);
  }

  Map<String, dynamic> philomenaTag({
    required String name,
    required String category,
    int images = 10,
  }) => {
    'id': name.hashCode,
    'name': name,
    'images': images,
    'category': category,
  };

  Map<String, dynamic> e621Tag({
    required String name,
    required int category,
    int count = 10,
  }) => {
    'id': name.hashCode,
    'name': name,
    'post_count': count,
    'category': category,
  };

  group('searchSourceCharacters', () {
    test('Derpibooru returns only character tags (oc + character)', () async {
      final fake = fakeTagDio(
        philomenaTags: [
          philomenaTag(name: 'twilight sparkle', category: 'character'),
          philomenaTag(name: 'oc:twilight', category: 'oc'),
          philomenaTag(name: 'earth pony', category: 'species'),
          philomenaTag(name: 'artist:foo', category: 'origin'),
        ],
      );
      final List<Tag> tags = await searchSourceCharacters(
        query: 'twilight',
        host: SourceCharacterHost.derpibooru,
        dio: fake.dio,
      );
      expect(tags.map((tag) => tag.name), ['twilight sparkle', 'oc:twilight']);
      expect(tags.map((tag) => tag.category), [4, 4]);
      expect(fake.requests(), 1);
    });

    test('e621 asks the server for character tags only, by count', () async {
      final fake = fakeTagDio(
        e621Tags: [
          e621Tag(name: 'twilight_sparkle', category: 4, count: 500),
          e621Tag(name: 'twilight_sparkle_(mlp)', category: 4, count: 12),
        ],
      );
      final List<Tag> tags = await searchSourceCharacters(
        query: 'twilight',
        host: SourceCharacterHost.e621,
        dio: fake.dio,
      );
      expect(tags.map((tag) => tag.name), [
        'twilight_sparkle',
        'twilight_sparkle_(mlp)',
      ]);
      expect(fake.queries.single['search[category]'], 4);
      expect(fake.queries.single['search[name_matches]'], 'twilight*');
      expect(fake.queries.single['search[order]'], 'count');
    });

    test('a query under 3 characters makes no request', () async {
      final fake = fakeTagDio();
      expect(
        await searchSourceCharacters(
          query: 'tw',
          host: SourceCharacterHost.e621,
          dio: fake.dio,
        ),
        isEmpty,
      );
      expect(fake.requests(), 0);
    });

    test('an unreachable source throws a friendly error', () async {
      final fake = fakeTagDio(status: 500);
      await expectLater(
        searchSourceCharacters(
          query: 'twilight',
          host: SourceCharacterHost.e621,
          dio: fake.dio,
        ),
        throwsA(
          isA<SourceCharacterSearchException>().having(
            (e) => e.message,
            'message',
            contains('e621'),
          ),
        ),
      );
    });
  });

  group('SourceCharacterHost + SourceCharacterRef', () {
    test('fromKey round-trips both hosts, unknown keys are null', () {
      expect(
        SourceCharacterHost.fromKey('derpibooru'),
        SourceCharacterHost.derpibooru,
      );
      expect(SourceCharacterHost.fromKey('e621'), SourceCharacterHost.e621);
      expect(SourceCharacterHost.fromKey('ponybooru'), isNull);
      expect(SourceCharacterHost.fromKey(null), isNull);
    });

    test('SourceCharacterRef round-trips through JSON', () {
      const SourceCharacterRef ref = SourceCharacterRef(
        tag: 'twilight sparkle',
        host: SourceCharacterHost.derpibooru,
      );
      expect(ref.toJson(), {'tag': 'twilight sparkle', 'source': 'derpibooru'});
      expect(SourceCharacterRef.fromJson(ref.toJson()), ref);
    });
  });
}
