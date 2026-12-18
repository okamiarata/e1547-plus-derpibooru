import 'package:e1547/post/data/ehentai.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

StreamingSource src(
  StreamingSourceKind kind, {
  String baseUrl = '',
  String username = '',
  bool nsfw = false,
}) => StreamingSource(
  name: kind.name,
  kind: kind,
  baseUrl: baseUrl,
  username: username,
  nsfw: nsfw,
);

void main() {
  test('§662 streaming presets prioritize streaming, no new radio/podcast', () {
    bool has(String name, MultimediaSourceCategory category) =>
        streamingPresets.any((p) => p.name == name && p.category == category);
    expect(has('Picarto', MultimediaSourceCategory.streaming), isTrue);
    expect(has('Kick', MultimediaSourceCategory.streaming), isTrue);
    expect(has('Twitch', MultimediaSourceCategory.streaming), isTrue);
    expect(
      has('Anivexa (self-hosted)', MultimediaSourceCategory.video),
      isTrue,
    );
    expect(has('AnimeAV1', MultimediaSourceCategory.video), isFalse);
    expect(has('Anikoto', MultimediaSourceCategory.video), isTrue);
    // §690: AnimeFenix removed (no longer active).
    expect(has('AnimeFenix', MultimediaSourceCategory.video), isFalse);
    expect(has('AnimeFenix', MultimediaSourceCategory.streaming), isFalse);
    for (final String name in [
      'Hentaiser',
      'Murrtube',
      'Lustpress (self-hosted)',
      'JableTV',
      'MissAV',
      'SupJav',
      'Huangguo',
    ]) {
      final StreamingPreset preset = streamingPresets.firstWhere(
        (p) => p.name == name,
      );
      expect(preset.nsfw, isTrue, reason: name);
      expect(preset.category, MultimediaSourceCategory.video, reason: name);
    }
    // Existing radio/podcast presets stay; §662 adds none there.
    expect(
      streamingPresets.where(
        (p) =>
            p.category == MultimediaSourceCategory.radio &&
            p.name.contains('662'),
      ),
      isEmpty,
    );
  });

  test('§662 Picarto/Twitch/Kick parsers and OAuth honesty', () {
    final picarto = parsePicartoOnline([
      {
        'name': 'artist_one',
        'title': 'Drawing live',
        'thumbnail': 'https://example.com/t.jpg',
        'adult': true,
      },
    ], src(StreamingSourceKind.picarto));
    expect(picarto.single.url, 'https://picarto.tv/artist_one');
    expect(picarto.single.nsfw, isTrue);

    final twitch = parseTwitchStreams({
      'data': [
        {
          'user_login': 'streamer',
          'user_name': 'Streamer',
          'title': 'Live',
          'thumbnail_url': 'https://example.com/{width}x{height}.jpg',
          'is_mature': true,
        },
      ],
    }, src(StreamingSourceKind.twitch));
    expect(twitch.single.thumbnailUrl, 'https://example.com/640x360.jpg');
    expect(twitch.single.nsfw, isTrue);
    expect(twitchOAuthAuthorizeUrl(), contains('localhost%3A3000'));
    expect(twitchOAuthAuthorizeUrl(), isNot(contains('okamiarata.xyz')));

    final kick = parseKickLivestreams({
      'data': [
        {
          'channel': {'slug': 'kickuser'},
          'session_title': 'Live',
          'thumbnail': {'url': 'https://example.com/k.jpg'},
        },
      ],
    }, src(StreamingSourceKind.kick));
    expect(kick.single.url, 'https://kick.com/kickuser');
    expect(
      kickOAuthAuthorizeUrl(redirectUri: null, codeChallenge: 'x'),
      isNull,
    );
    expect(
      kickOAuthAuthorizeUrl(
        redirectUri: 'https://example.com/callback',
        codeChallenge: 'challenge',
      ),
      contains('user%3Aread'),
    );
  });

  test('§663 Anivexa/AnimeAV1/Lustpress/YouTube parsers', () {
    final anivexa = parseAnivexaEpisodes(
      {
        'providerA': [
          {'episode': 2, 'title': 'Second'},
        ],
      },
      src(
        StreamingSourceKind.anivexa,
        baseUrl: 'https://anivexa.example',
        username: '12345',
      ),
    );
    expect(
      anivexa.single.url,
      'https://anivexa.example/watch/providerA/12345/sub/providerA-2',
    );

    final av1 = parseAnimeAv1Results([
      {'title': 'Serie', 'slug': 'serie-1', 'poster': 'https://e/p.jpg'},
    ], src(StreamingSourceKind.animeav1));
    expect(av1.single.url, 'https://animeav1.com/media/serie-1');

    final lust = parseLustpressResults([
      {
        'title': 'Video',
        'video': 'https://example.com/embed/1',
        'thumbnail': 'https://example.com/t.jpg',
      },
      {'title': 'Bad', 'video': 'javascript:alert(1)'},
    ], src(StreamingSourceKind.lustpress, nsfw: true));
    expect(lust, hasLength(1));
    expect(lust.single.nsfw, isTrue);

    final yt = parseYouTubeApiSearch({
      'items': [
        {
          'id': {'videoId': 'abc123'},
          'snippet': {
            'title': 'Song',
            'thumbnails': {
              'high': {'url': 'https://example.com/y.jpg'},
            },
          },
        },
      ],
    }, src(StreamingSourceKind.youtube));
    expect(yt.single.url, 'https://www.youtube-nocookie.com/embed/abc123');
    expect(youTubeOAuthScope, contains('youtube.readonly'));
  });

  test('§663 lyrics/subtitles parsers', () {
    final LyricsResult? track = parseLrclibTrack({
      'trackName': 'Song',
      'artistName': 'Artist',
      'plainLyrics': 'hello',
      'syncedLyrics': '[00:01.50]hello\n[00:03.00]world',
    });
    expect(track!.syncedLines, hasLength(2));
    expect(track.syncedLines.first.start.inMilliseconds, 1500);

    final srt = parseSrtOrVtt(
      '1\n00:00:01,000 --> 00:00:02,500\nHola <i>mundo</i>\n\n'
      '2\n00:00:03.000 --> 00:00:04.000\nOtra línea\n',
    );
    expect(srt, hasLength(2));
    expect(srt.first.text, 'Hola mundo');
    expect(
      timedTextAt(srt, const Duration(milliseconds: 1500))!.text,
      'Hola mundo',
    );

    final open = parseOpenSubtitlesSearch({
      'data': [
        {
          'attributes': {
            'language': 'es',
            'release': 'Release',
            'files': [
              {'file_id': 42, 'file_name': 'movie.es.srt'},
            ],
          },
        },
      ],
    });
    expect(open.single.fileId, 42);
  });

  test('§664 reference smart folders encode/filter', () {
    final List<ReferenceSmartFolder> folders = decodeReferenceSmartFolders(
      encodeReferenceSmartFolders([
        const ReferenceSmartFolder(
          name: 'Manos',
          query: 'manos',
          categoryValue: 'anatomia',
        ),
      ]),
    );
    expect(folders.single.name, 'Manos');
    final StudioReference match = StudioReference(
      title: 'Estudio de manos',
      categoryType: StudioReferenceCategory.tag,
      categoryValue: 'anatomia',
    );
    final StudioReference miss = StudioReference(
      title: 'Paisaje',
      categoryType: StudioReferenceCategory.tag,
      categoryValue: 'fondo',
    );
    expect(folders.single.apply([match, miss]), [match]);
    expect(decodeReferenceSmartFolders('not json'), isEmpty);
  });

  test('§662 EH official metadata parent/current/size fields', () {
    final EhentaiGallery gallery = ehentaiGalleryFromMetadata(
      'https://e-hentai.org',
      {
        'gid': 100,
        'token': 'abc',
        'title': 'Gallery',
        'category': 'Manga',
        'filecount': 3,
        'rating': '4.5',
        'tags': ['artist:test'],
        'parent_gid': 90,
        'current_gid': 101,
        'filesize': 10485760,
        'torrentcount': 2,
      },
    )!;
    expect(gallery.parentGid, 90);
    expect(gallery.currentGid, 101);
    expect(gallery.toPost().description, contains('Parent gallery: 90'));
    expect(gallery.toPost().description, contains('Current version: 101'));
    expect(gallery.toPost().description, contains('Size: 10.0 MB'));
  });

  test('§662 Picarto commissions/shop catalog next to BOOTH/Itaku', () {
    expect(
      commissionPlatformById('picarto-commissions')!.url,
      'https://picarto.tv/explore/commissions',
    );
    expect(
      commissionPlatformById('picarto-shop')!.url,
      'https://picarto.tv/explore/shop',
    );
    expect(
      commissionPlatformById('itaku')!.note,
      contains('Already a Gallery source'),
    );
  });
}
