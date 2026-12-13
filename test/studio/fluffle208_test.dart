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

/// §208 Fluffle reverse image search: public API, no key,
/// POST /exact-search-by-file with a custom User-Agent,
/// 4 MiB limit, URL downloaded on-device first.
void main() {
  const Map<String, Object?> payload = {
    'id': 'search-1',
    'results': [
      {
        'id': 'a',
        'distance': 0.42,
        'match': 'probable',
        'platform': 'Fur Affinity',
        'url': 'https://www.furaffinity.net/view/7/',
        'isSfw': true,
        'thumbnail': {
          'width': 256,
          'centerX': 50,
          'height': 256,
          'centerY': 50,
          'url': 'https://fluffle.xyz/thumb/a.jpg',
        },
        'authors': [
          {'id': 'okamiarata', 'name': 'okamiarata'},
        ],
      },
      {
        'id': 'b',
        'distance': 0.01,
        'match': 'exact',
        'platform': 'e621',
        'url': 'https://e621.net/posts/42',
        'isSfw': false,
        'thumbnail': null,
        'authors': [
          {'id': 'some_artist', 'name': 'some_artist'},
        ],
      },
    ],
  };

  FluffleClient clientResponding(
    int status,
    Object? body, {
    void Function(RequestOptions options)? onRequest,
    List<int>? downloadBytes,
    int downloadStatus = 200,
  }) {
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://api.fluffle.xyz'));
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
    final Dio downloadDio = Dio();
    downloadDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.resolve(
            Response<List<int>>(
              requestOptions: options,
              data: downloadBytes ?? [1, 2, 3],
              statusCode: downloadStatus,
            ),
          );
        },
      ),
    );
    return FluffleClient(dio: dio, downloadDio: downloadDio);
  }

  group('FluffleClient (§208)', () {
    test('searchByImage posts File/Limit with custom User-Agent', () async {
      late RequestOptions seen;
      final FluffleClient client = clientResponding(
        200,
        payload,
        onRequest: (options) => seen = options,
      );
      final List<FluffleResult> results = await client.searchByImage(
        Uint8List.fromList([1, 2, 3]),
        filename: 'art.png',
      );
      expect(seen.path, '/exact-search-by-file');
      expect(seen.method, 'POST');
      expect(
        seen.headers['User-Agent'],
        'FluffyHoof/main (by okamiarata on GitHub)',
      );
      expect(seen.headers.containsKey('x-api-key'), isFalse);
      final FormData form = seen.data as FormData;
      expect(form.files.single.key, 'File');
      expect(form.files.single.value.filename, 'art.png');
      expect(form.fields.single.key, 'Limit');
      // Closest first; nsfw from isSfw; thumbnail optional.
      expect(results.map((r) => r.platform), ['e621', 'Fur Affinity']);
      expect(results.first.nsfw, isTrue);
      expect(results.first.thumbnailUrl, isNull);
      expect(results.last.authors, ['okamiarata']);
      expect(results.last.match, 'probable');
    });

    test('over 4 MiB is rejected before any request', () async {
      bool requested = false;
      final FluffleClient client = clientResponding(
        200,
        payload,
        onRequest: (_) => requested = true,
      );
      expect(
        () => client.searchByImage(
          Uint8List(FluffleClient.maxBytes + 1),
          filename: 'big.png',
        ),
        throwsA(
          isA<FluffleException>().having(
            (e) => e.message,
            'message',
            contains('4 MiB'),
          ),
        ),
      );
      expect(requested, isFalse);
    });

    test('searchByUrl downloads on-device then uploads', () async {
      late RequestOptions seen;
      final FluffleClient client = clientResponding(
        200,
        payload,
        onRequest: (options) => seen = options,
        downloadBytes: [9, 8, 7, 6],
      );
      final List<FluffleResult> results = await client.searchByUrl(
        'https://example.com/art/wolf.png',
      );
      expect(results, hasLength(2));
      final FormData form = seen.data as FormData;
      expect(form.files.single.value.filename, 'wolf.png');
      expect(
        () => client.searchByUrl('ftp://example.com/art.png'),
        throwsA(isA<FluffleException>()),
      );
    });

    test('429 and API errors are honest', () async {
      expect(
        () => clientResponding(
          429,
          '',
        ).searchByImage(Uint8List.fromList([1]), filename: 'a.png'),
        throwsA(
          isA<FluffleException>().having(
            (e) => e.message,
            'message',
            contains('one search at a time'),
          ),
        ),
      );
      expect(
        () => clientResponding(422, {
          'errors': [
            {'code': null, 'message': 'not an image'},
          ],
        }).searchByImage(Uint8List.fromList([1]), filename: 'a.png'),
        throwsA(
          isA<FluffleException>().having(
            (e) => e.message,
            'message',
            contains('not an image'),
          ),
        ),
      );
    });
  });

  group('Reverse page Fluffle engine (§208)', () {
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

    testWidgets('selector switches to Fluffle, no key field', (tester) async {
      final FluffleClient client = clientResponding(200, payload);
      await tester.pumpWidget(
        env.app(
          FuzzySearchPage(fluffleClient: client),
          providers: [Provider<AppStorage>.value(value: storage)],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Your FuzzySearch API key'), findsOneWidget);
      await tester.tap(find.text('Fluffle'));
      await tester.pumpAndSettle();
      expect(find.text('Your FuzzySearch API key'), findsNothing);
      expect(find.textContaining('No API key needed'), findsOneWidget);
      final Finder urlField = find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == 'Image URL',
      );
      await tester.enterText(urlField, 'https://example.com/art.jpg');
      await tester.tap(find.text('Search by URL'));
      await tester.pumpAndSettle();
      expect(find.textContaining('2 matches'), findsOneWidget);
      expect(find.text('e621'), findsOneWidget);
      expect(find.text('Fur Affinity'), findsOneWidget);
      expect(find.textContaining('exact match'), findsOneWidget);
    });
  });
}
