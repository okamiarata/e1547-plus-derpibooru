import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../_support/environment.dart';
import '../_support/harness.dart';

/// §207 FuzzySearch reverse image search: client shape from
/// the OpenAPI (x-api-key, /v1/url, /v1/image), honest
/// 401/429, and the page asking for the user's own key.
void main() {
  const List<Map<String, Object?>> payload = [
    {
      'site': 'e621',
      'site_id': 42,
      'site_id_str': '42',
      'url': 'https://static1.e621.net/data/ab/cd/image.jpg',
      'filename': 'image.jpg',
      'artists': ['some_artist'],
      'tags': ['wolf'],
      'rating': 'adult',
      'distance': 3,
      'site_info': {
        'sources': ['https://www.furaffinity.net/view/7/'],
      },
    },
    {
      'site': 'FurAffinity',
      'site_id': 7,
      'site_id_str': '7',
      'url': 'https://d.furaffinity.net/art/x/1.jpg',
      'filename': '1.jpg',
      'artists': ['okamiarata'],
      'tags': <String>[],
      'rating': 'general',
      'distance': 0,
      'site_info': {'file_id': 99},
    },
  ];

  FuzzySearchClient clientResponding(
    int status,
    Object? body, {
    void Function(RequestOptions options)? onRequest,
  }) {
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://api.fuzzysearch.net'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          onRequest?.call(options);
          handler.resolve(
            Response<Object?>(
              requestOptions: options,
              data: body,
              statusCode: status,
            ),
          );
        },
      ),
    );
    return FuzzySearchClient(dio: dio, apiKey: 'user-own-key');
  }

  group('FuzzySearchClient (§207)', () {
    test('searchByUrl sends x-api-key and parses, closest first', () async {
      late RequestOptions seen;
      final FuzzySearchClient client = clientResponding(
        200,
        payload,
        onRequest: (options) => seen = options,
      );
      final List<FuzzySearchResult> results = await client.searchByUrl(
        'https://example.com/art.jpg',
      );
      expect(seen.path, '/v1/url');
      expect(seen.queryParameters['url'], 'https://example.com/art.jpg');
      expect(seen.headers['x-api-key'], 'user-own-key');
      expect(results.map((r) => r.site), ['FurAffinity', 'e621']);
      expect(
        results.first.submissionUrl,
        'https://www.furaffinity.net/view/7/',
      );
      expect(results.last.submissionUrl, 'https://e621.net/posts/42');
      expect(results.last.nsfw, isTrue);
      expect(results.last.sources, ['https://www.furaffinity.net/view/7/']);
    });

    test('searchByImage uploads multipart field image', () async {
      late RequestOptions seen;
      final FuzzySearchClient client = clientResponding(
        200,
        payload,
        onRequest: (options) => seen = options,
      );
      await client.searchByImage(
        Uint8List.fromList([1, 2, 3]),
        filename: 'art.png',
      );
      expect(seen.path, '/v1/image');
      expect(seen.method, 'POST');
      final FormData form = seen.data as FormData;
      expect(form.files.single.key, 'image');
      expect(form.files.single.value.filename, 'art.png');
    });

    test('401 and 429 are honest errors, no guest fallback', () async {
      expect(
        () => clientResponding(401, '').searchByUrl('https://x/y.jpg'),
        throwsA(
          isA<FuzzySearchException>().having(
            (e) => e.message,
            'message',
            contains('rejected the API key'),
          ),
        ),
      );
      expect(
        () => clientResponding(429, '').searchByUrl('https://x/y.jpg'),
        throwsA(
          isA<FuzzySearchException>().having(
            (e) => e.message,
            'message',
            contains('rate limit'),
          ),
        ),
      );
    });

    test('result JSON round-trips the documented fields', () {
      final FuzzySearchResult? result = FuzzySearchResult.fromJson(
        jsonDecode(jsonEncode(payload.first)),
      );
      expect(result?.siteId, '42');
      expect(result?.distance, 3);
      expect(FuzzySearchResult.fromJson({'site': 'e621'}), isNull);
    });
  });

  group('FuzzySearchPage (§207)', () {
    late TestEnvironment env;
    late AppStorage storage;

    setUpAll(() async {
      await initializeTestApp();
      env = await TestEnvironment.start();
      storage = AppStorage(
        preferences: await SharedPreferences.getInstance(),
        temporaryFiles: '.',
        queryCache: CachedQuery.asNewInstance(),
        sqlite: env.sqlite,
      );
    });
    tearDownAll(() => env.dispose());

    testWidgets('asks for the user key and searches by URL', (tester) async {
      final FuzzySearchClient client = clientResponding(200, payload);
      await tester.pumpWidget(
        env.app(
          FuzzySearchPage(client: client),
          providers: [Provider<AppStorage>.value(value: storage)],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Reverse image search'), findsWidgets);
      expect(find.text('Your FuzzySearch API key'), findsOneWidget);
      expect(find.textContaining('no guest search'), findsNothing);
      final Finder urlField = find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == 'Image URL',
      );
      await tester.enterText(urlField, 'https://example.com/art.jpg');
      await tester.tap(find.text('Search by URL'));
      await tester.pumpAndSettle();
      expect(find.textContaining('2 matches'), findsOneWidget);
      expect(find.text('FurAffinity'), findsOneWidget);
      expect(find.text('e621'), findsOneWidget);
    });
  });
}
