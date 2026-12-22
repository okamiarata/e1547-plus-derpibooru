import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§748 AniPM player', () {
    const StreamingSource anipm = StreamingSource(
      name: 'AniPM',
      kind: StreamingSourceKind.anipm,
      baseUrl: 'https://anipm.pk',
    );

    test('§893 episode number builds the ?ep= route (HAR)', () {
      final List<StreamingEntry> episodes = parseAniPmEpisodes(
        {
          'id': 1544,
          'title': 'Beastars',
          'episodes': [
            {'number': 1, 'token': 'abc123', 'sub': true},
            {'number': 2, 'ep': 'def456', 'dub': true},
          ],
        },
        anipm,
        'beastars-1544-mncqeq',
      );
      expect(
        episodes.first.url,
        'https://anipm.pk/anime/beastars-1544-mncqeq?ep=1',
      );
      expect(episodes.last.url, contains('?ep=2'));
      expect(episodes.first.category, 'SUB');
      expect(isEpisodePageUrl(episodes.first.url), isTrue);
      expect(episodePlayerIsolationJs(episodes.first.url), isNotNull);
    });

    test('Home Anime/Episodes variants differ', () async {
      final List<RequestOptions> requests = [];
      final Dio dio = Dio()
        ..httpClientAdapter = _Fake((options) {
          requests.add(options);
          if (options.uri.path == '/latest') {
            return ResponseBody.fromString(
              '<a href="/anime/beastars-1544-mncqeq?ep=tok1" '
              'title="Beastars Episode 1"></a>',
              200,
              headers: {
                Headers.contentTypeHeader: ['text/html; charset=utf-8'],
              },
            );
          }
          return ResponseBody.fromString(
            jsonEncode({
              'items': [
                {
                  'id': 1544,
                  'title': 'Beastars',
                  'routeId': 'beastars-1544-mncqeq',
                },
              ],
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        });
      final List<StreamingEntry> anime = await browseStreamingDefinedSection(
        anipm,
        StreamingBrowseMode.newStreams,
        dio: dio,
      );
      expect(anime.single.isFolder, isTrue);
      expect(requests.single.uri.queryParameters['sort'], 'newest');
      final List<StreamingEntry> episodes = await browseStreamingDefinedSection(
        anipm,
        StreamingBrowseMode.newStreams,
        dio: dio,
        urlOverride: 'https://anipm.pk/latest',
      );
      expect(episodes.single.isFolder, isFalse);
      expect(episodes.single.url, contains('?ep=tok1'));
      expect(requests.last.uri.path, '/latest');
    });

    test('category folders filter by genre/tag, open as series', () async {
      expect(
        streamingIsCategoryFolderUrl('https://anipm.pk/anime?genre=Ecchi'),
        isTrue,
      );
      expect(
        streamingIsCategoryFolderUrl('https://anipm.pk/anime?tag=Cars'),
        isTrue,
      );
      expect(
        streamingIsCategoryFolderUrl(
          'https://anipm.pk/anime/beastars-1544-mncqeq',
        ),
        isFalse,
      );
      final List<RequestOptions> requests = [];
      final Dio dio = Dio()
        ..httpClientAdapter = _Fake((options) {
          requests.add(options);
          return ResponseBody.fromString(
            jsonEncode({
              'items': [
                {'id': 1, 'title': 'Filtered', 'routeId': 'filtered-1-aaaaaa'},
              ],
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        });
      await browseStreamingSource(
        anipm,
        path: 'https://anipm.pk/anime?genre=Ecchi',
        dio: dio,
      );
      expect(requests.last.uri.queryParameters['genre'], 'Ecchi');
      await browseStreamingSource(
        anipm,
        path: 'https://anipm.pk/anime?tag=Cars',
        dio: dio,
      );
      expect(requests.last.uri.queryParameters['tag'], 'Cars');
      await searchStreamingSource(anipm, 'genre:Action', dio: dio);
      expect(requests.last.uri.queryParameters['genre'], 'Action');
    });

    test('Home newest and Hot score differ', () async {
      final List<RequestOptions> requests = [];
      final Dio dio = Dio()
        ..httpClientAdapter = _Fake((options) {
          requests.add(options);
          return ResponseBody.fromString(
            jsonEncode({
              'items': [
                {'id': 1, 'title': 'X', 'routeId': 'x-1-aaaaaa'},
              ],
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        });
      await browseStreamingDefinedSection(
        anipm,
        StreamingBrowseMode.newStreams,
        dio: dio,
      );
      expect(requests.last.uri.queryParameters['sort'], 'newest');
      await browseStreamingDefinedSection(
        anipm,
        StreamingBrowseMode.popular,
        dio: dio,
      );
      expect(requests.last.uri.queryParameters['sort'], 'score');
    });

    test('Search Episodes variant gives episode cards', () async {
      final Dio dio = Dio()
        ..httpClientAdapter = _Fake((options) {
          if (options.uri.path.contains('/series/')) {
            return ResponseBody.fromString(
              jsonEncode({
                'id': 1544,
                'title': 'Beastars',
                'episodes': [
                  {'number': 1, 'token': 'tok1', 'sub': true},
                ],
              }),
              200,
              headers: {
                Headers.contentTypeHeader: ['application/json'],
              },
            );
          }
          return ResponseBody.fromString(
            jsonEncode({
              'items': [
                {
                  'id': 1544,
                  'title': 'Beastars',
                  'routeId': 'beastars-1544-mncqeq',
                },
              ],
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        });
      final List<StreamingEntry> anime = await searchStreamingSource(
        anipm,
        'Beastars',
        dio: dio,
      );
      expect(anime.single.isFolder, isTrue);
      final List<StreamingEntry> episodes = await searchStreamingSource(
        anipm,
        'Beastars',
        path: 'episodes',
        dio: dio,
      );
      expect(episodes.single.isFolder, isFalse);
      expect(episodes.single.url, contains('?ep=1'));
    });

    test('History guest empty, never site assets', () async {
      final Dio dio = Dio()
        ..httpClientAdapter = _Fake(
          (_) => ResponseBody.fromString(
            '<link rel="icon" href="/favicon.ico">'
            '<link href="/favicon-32x32.png">'
            '<script src="/assets/query-abc.js"></script>'
            '<link href="/assets/index-abc.css">'
            '<a href="/library">library</a>',
            200,
            headers: {
              Headers.contentTypeHeader: ['text/html; charset=utf-8'],
            },
          ),
        );
      expect(
        await browseStreamingDefinedSection(
          anipm,
          StreamingBrowseMode.history,
          dio: dio,
        ),
        isEmpty,
      );
      // §742 filter itself drops every asset shape.
      for (final String asset in [
        'https://anipm.pk/favicon.ico',
        'https://anipm.pk/apple-touch-icon.png',
        'https://anipm.pk/assets/motion-abc.js',
        'https://anipm.pk/assets/index-abc.css',
      ]) {
        expect(streamingUrlIsSiteAsset(Uri.parse(asset)), isTrue);
      }
      final List<StreamingEntry> scraped = parseStreamingDefinedCards(
        '<a href="/favicon.ico">x</a><a href="/assets/a.js">y</a>',
        anipm,
        'https://anipm.pk/library#history',
      );
      expect(scraped, isEmpty);
    });

    test('local playlist folders list per host', () {
      final List<StreamingEntry> folders = streamingLocalPlaylistFolders([
        'anipm.pk|Favoritos',
        'other.example|Nope',
      ], anipm);
      expect(folders.single.title, 'Favoritos');
      expect(folders.single.isFolder, isTrue);
      expect(folders.single.url, startsWith('fluffy-playlist://'));
    });

    test('§893 no token still uses ?ep=<number>, never /episode-<n>', () {
      final List<StreamingEntry> episodes = parseAniPmEpisodes(
        {
          'title': 'Beastars',
          'episodes': [
            {'number': 3},
          ],
        },
        anipm,
        'beastars-1544-mncqeq',
      );
      expect(
        episodes.single.url,
        'https://anipm.pk/anime/beastars-1544-mncqeq?ep=3',
      );
      expect(isEpisodePageUrl(episodes.single.url), isTrue);
    });
  });
}

class _Fake implements HttpClientAdapter {
  _Fake(this.handler);
  final ResponseBody Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async => handler(options);

  @override
  void close({bool force = false}) {}
}
