import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

class _Fake implements HttpClientAdapter {
  _Fake(this.handler);
  final ResponseBody Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

StreamingSource _src() => const StreamingSource(
  name: 'YouTube',
  kind: StreamingSourceKind.youtube,
  baseUrl: 'https://www.youtube.com',
  secret: 'SID=x',
);

Map<String, Object?> _lockup(
  String id,
  String title, {
  bool playlist = false,
}) => {
  'lockupViewModel': {
    'contentId': id,
    'contentType': playlist
        ? 'LOCKUP_CONTENT_TYPE_PLAYLIST'
        : 'LOCKUP_CONTENT_TYPE_VIDEO',
    'contentImage': {
      playlist ? 'collectionThumbnailViewModel' : 'thumbnailViewModel': {
        if (playlist)
          'primaryThumbnail': {
            'thumbnailViewModel': {
              'image': {
                'sources': [
                  {'url': 'https://i.ytimg.com/vi/abcdefghijk/hq.jpg'},
                ],
              },
            },
          }
        else
          'image': {
            'sources': [
              {'url': 'https://i.ytimg.com/vi/$id/hq.jpg'},
            ],
          },
      },
    },
    'metadata': {
      'lockupMetadataViewModel': {
        'title': {'content': title},
        'metadata': {
          'contentMetadataViewModel': {
            'metadataRows': [
              {
                'metadataParts': [
                  {
                    'text': {'content': 'Canal Lobo'},
                  },
                ],
              },
            ],
          },
        },
      },
    },
  },
};

void main() {
  group('§855 YouTube HAR Drive 2026-12-21', () {
    test('lockup video + playlist parse', () {
      final entries = parseYouTubeInnertubeCards({
        'contents': [
          _lockup('abcdefghijk', 'Video lobo'),
          _lockup('PL1234567890abc', 'Mi lista', playlist: true),
        ],
      }, _src());
      expect(entries, hasLength(2));
      expect(entries.first.url, 'https://www.youtube.com/watch?v=abcdefghijk');
      expect(entries.first.author, 'Canal Lobo');
      expect(entries.last.isFolder, isTrue);
      expect(
        entries.last.url,
        'https://www.youtube.com/playlist?list=PL1234567890abc',
      );
    });

    test('shorts, channel and playlistVideo parse', () {
      final entries = parseYouTubeInnertubeCards({
        'a': {
          'shortsLockupViewModel': {
            'entityId': 'shorts-shelf-item-ZNHpgts7uJY',
            'accessibilityText': 'Short furry, 1.9 mil vistas',
            'onTap': {
              'innertubeCommand': {
                'commandMetadata': {
                  'webCommandMetadata': {'url': '/shorts/ZNHpgts7uJY'},
                },
              },
            },
          },
        },
        'b': {
          'channelRenderer': {
            'channelId': 'UCFYHvt4PDHHNyuuXbUG0jSg',
            'title': {'simpleText': 'carleaux'},
            'navigationEndpoint': {
              'browseEndpoint': {'canonicalBaseUrl': '/@carleaux'},
            },
            'thumbnail': {
              'thumbnails': [
                {'url': '//yt3.googleusercontent.com/a.jpg'},
              ],
            },
          },
        },
        'c': {
          'playlistVideoRenderer': {
            'videoId': 'U4ffxmk_sF8',
            'title': {
              'runs': [
                {'text': 'Watch later video'},
              ],
            },
            'shortBylineText': {
              'runs': [
                {'text': 'Canal'},
              ],
            },
          },
        },
      }, _src());
      expect(entries, hasLength(3));
      expect(entries[0].url, contains('/shorts/ZNHpgts7uJY'));
      expect(entries[1].creatorId, 'UCFYHvt4PDHHNyuuXbUG0jSg');
      expect(entries[2].title, 'Watch later video');
    });

    test('browse targets match HAR browseIds', () {
      expect(
        youTubeBrowseTarget(StreamingBrowseMode.follows)?.browseId,
        'FEsubscriptions',
      );
      expect(
        youTubeBrowseTarget(StreamingBrowseMode.favourites)?.browseId,
        'VLLL',
      );
      expect(
        youTubeBrowseTarget(StreamingBrowseMode.watchLater)?.browseId,
        'VLWL',
      );
      expect(
        youTubeBrowseTarget(StreamingBrowseMode.playlists)?.browseId,
        'FEplaylist_aggregation',
      );
      expect(
        youTubeBrowseTarget(StreamingBrowseMode.history)?.browseId,
        'FEhistory',
      );
      expect(
        youTubeBrowseTarget(
          StreamingBrowseMode.follows,
          variant: 'manageFollows',
        )?.browseId,
        'FEchannels',
      );
      expect(
        streamingDefinedSectionUrl(_src(), StreamingBrowseMode.profile),
        'https://www.youtube.com/feed/you',
      );
    });

    test('Following posts Innertube browse FEsubscriptions', () async {
      final fake = _Fake(
        (options) => ResponseBody.fromString(
          ")]}'\n${jsonEncode({
            'contents': [_lockup('abcdefghijk', 'Siguiendo')],
          })}",
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        ),
      );
      final dio = Dio()..httpClientAdapter = fake;
      final entries = await browseStreamingDefinedSection(
        _src(),
        StreamingBrowseMode.follows,
        dio: dio,
      );
      expect(entries, hasLength(1));
      expect(fake.requests.single.uri.path, '/youtubei/v1/browse');
      final body = fake.requests.single.data as Map;
      expect(body['browseId'], 'FEsubscriptions');
    });

    test('continuation token extracted', () {
      expect(
        youTubeContinuationOf({
          'x': {
            'continuationItemRenderer': {
              'continuationEndpoint': {
                'continuationCommand': {'token': 'TOK'},
              },
            },
          },
        }),
        'TOK',
      );
    });

    test('heart syncs signed in', () {
      expect(streamingLikeSyncsWithAccount(_src()), isTrue);
    });
  });
}
