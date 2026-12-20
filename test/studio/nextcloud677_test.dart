import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §677: Nextcloud own server (Okami tablet 2026-12-17:
/// server URL + username/password → raw 404 DioException
/// with Retry). The app derives
/// remote.php/dav/files/<user>/ from the base URL,
/// accepts a full WebDAV URL without duplicating it,
/// validates the app-password sign-in, and errors by
/// cause (Sign in / Edit account), never raw.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.status, [this.body = '']);

  final int status;
  final String body;
  Uri? lastUri;
  String? lastMethod;
  Map<String, dynamic> lastHeaders = {};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastUri = options.uri;
    lastMethod = options.method;
    lastHeaders = options.headers;
    return ResponseBody.fromString(
      body,
      status,
      headers: {
        Headers.contentTypeHeader: ['text/plain'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('§677 Nextcloud base URL derives the WebDAV path', () {
    String? n(String raw, {String user = 'okami'}) => normalizeOwnServerUrl(
      StreamingSourceKind.nextcloud,
      raw,
      username: user,
    );
    expect(
      n('https://cloud.example.com'),
      'https://cloud.example.com/remote.php/dav/files/okami/',
    );
    expect(
      n('cloud.example.com'),
      'https://cloud.example.com/remote.php/dav/files/okami/',
    );
    // Subpath install preserved.
    expect(
      n('https://example.com/nextcloud/'),
      'https://example.com/nextcloud/remote.php/dav/files/okami/',
    );
    // Web UI address stripped back to the install base.
    expect(
      n('https://cloud.example.com/index.php/apps/files/'),
      'https://cloud.example.com/remote.php/dav/files/okami/',
    );
    expect(
      n('https://example.com/nc/index.php/apps/dashboard'),
      'https://example.com/nc/remote.php/dav/files/okami/',
    );
    // Full WebDAV URL kept, never duplicated.
    expect(
      n('https://cloud.example.com/remote.php/dav/files/okami/'),
      'https://cloud.example.com/remote.php/dav/files/okami/',
    );
    expect(
      n('https://cloud.example.com/remote.php/dav/files/okami/Videos/'),
      'https://cloud.example.com/remote.php/dav/files/okami/Videos/',
    );
    // Legacy endpoint converts to the files path.
    expect(
      n('https://cloud.example.com/remote.php/webdav/'),
      'https://cloud.example.com/remote.php/dav/files/okami/',
    );
    // Port + LAN http kept; userinfo stripped.
    expect(
      n('http://192.168.1.10:8080'),
      'http://192.168.1.10:8080/remote.php/dav/files/okami/',
    );
    expect(n(''), isNull);
    expect(n('https://'), isNull);
  });

  test('§677 Jellyfin/Navidrome/Ampache/WebDAV normalize', () {
    expect(
      normalizeOwnServerUrl(
        StreamingSourceKind.jellyfin,
        'https://jelly.example.com/web/index.html',
      ),
      'https://jelly.example.com',
    );
    // §755: bare Jellyfin host:port is the LAN server
    // over http; forcing https broke sign-in.
    expect(
      normalizeOwnServerUrl(StreamingSourceKind.jellyfin, '192.168.1.10:8096'),
      'http://192.168.1.10:8096',
    );
    expect(
      normalizeOwnServerUrl(
        StreamingSourceKind.navidrome,
        'https://music.example.com/app/#/album',
      ),
      'https://music.example.com',
    );
    expect(
      normalizeOwnServerUrl(
        StreamingSourceKind.ampache,
        'https://amp.example.com/server/json.server.php',
      ),
      'https://amp.example.com',
    );
    expect(
      normalizeOwnServerUrl(
        StreamingSourceKind.webdav,
        'https://dav.example.com/files',
      ),
      'https://dav.example.com/files/',
    );
    // Komga keeps its Gallery normalization.
    expect(
      normalizeKomgaServerUrl('komga.example.com'),
      'https://komga.example.com',
    );
  });

  test('§677 browse saved Nextcloud account hits WebDAV', () async {
    final _Adapter adapter = _Adapter(
      207,
      '<?xml version="1.0"?><d:multistatus '
      'xmlns:d="DAV:"><d:response><d:href>'
      '/remote.php/dav/files/okami/</d:href></d:response>'
      '<d:response><d:href>/remote.php/dav/files/okami/'
      'clip.mp4</d:href></d:response></d:multistatus>',
    );
    final Dio dio = Dio()..httpClientAdapter = adapter;
    // Saved before §677 with only the server URL.
    const StreamingSource source = StreamingSource(
      name: 'Nextcloud',
      kind: StreamingSourceKind.nextcloud,
      baseUrl: 'https://cloud.example.com',
      username: 'okami',
      secret: 'app-password',
      authKind: 'pat',
    );
    final List<StreamingEntry> entries = await browseStreamingSource(
      source,
      dio: dio,
    );
    expect(adapter.lastMethod, 'PROPFIND');
    expect(
      adapter.lastUri.toString(),
      'https://cloud.example.com/remote.php/dav/files/okami/',
    );
    expect(
      adapter.lastHeaders['Authorization'],
      'Basic ${base64Encode(utf8.encode('okami:app-password'))}',
    );
    expect(entries.single.title, 'clip.mp4');
  });

  test('§677 sign-in validates app password before saving', () async {
    const StreamingSource source = StreamingSource(
      name: 'Nextcloud',
      kind: StreamingSourceKind.nextcloud,
      baseUrl: 'https://cloud.example.com',
      username: 'okami',
      secret: 'app-password',
      authKind: 'pat',
    );
    final _Adapter ok = _Adapter(207);
    final StreamingSource validated = await validateOwnServerSignIn(
      source,
      dio: Dio()..httpClientAdapter = ok,
    );
    expect(
      validated.baseUrl,
      'https://cloud.example.com/remote.php/dav/files/okami/',
    );
    expect(ok.lastHeaders['Depth'], '0');

    // Wrong app password: honest sign-in error, no save.
    await expectLater(
      validateOwnServerSignIn(
        source,
        dio: Dio()..httpClientAdapter = _Adapter(401),
      ),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          allOf(contains('sign in again'), isNot(contains('DioException'))),
        ),
      ),
    );
    // Wrong address: Edit account, not Retry-only.
    await expectLater(
      validateOwnServerSignIn(
        source,
        dio: Dio()..httpClientAdapter = _Adapter(404),
      ),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('Edit account'),
        ),
      ),
    );
    // Missing username/credential never validates.
    await expectLater(
      validateOwnServerSignIn(source.copyWith(username: '')),
      throwsA(isA<StateError>()),
    );
    await expectLater(
      validateOwnServerSignIn(source.copyWith(secret: '')),
      throwsA(isA<StateError>()),
    );
  });

  test('§677 errors by cause, UI example, no raw dump', () {
    final String notFound = friendlySourceError(
      'DioException [bad response]: The status code of '
      '404 has the following meaning: ...',
    );
    expect(notFound, contains('Edit account'));
    expect(notFound, isNot(contains('DioException')));
    expect(sessionErrorNeedsEditAccount(notFound), isTrue);
    expect(sessionErrorNeedsSignIn(notFound), isFalse);

    final String widget = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    // Base-URL example; app derives WebDAV, full URL ok.
    expect(widget, contains('https://cloud.example.com'));
    expect(widget, contains('Nextcloud server URL'));
    expect(widget, contains('validateOwnServerSignIn'));
    expect(widget, contains('showEditStreamingSourcePage'));
    expect(widget, contains("'Edit account'"));
    // Own-server credential field even for web-added
    // accounts; app password accepted in the app only.
    expect(widget, contains('source.isOwnServer'));
    expect(widget, contains('app password'));
  });
  test('§677 Picarto guest card preview/avatar and HLS', () async {
    const StreamingSource source = StreamingSource(
      name: 'Picarto',
      kind: StreamingSourceKind.picarto,
      baseUrl: 'https://picarto.tv/explore/stream',
    );
    final List<StreamingEntry> entries = parsePicartoOnline([
      {
        'name': 'KDhynamo',
        'title': 'Drawing live',
        'avatar': 'https://picarto.tv/avatar.jpg',
        'adult': false,
        'category': 'Digital Art',
        'thumbnails': {
          'web': 'https://picarto.tv/thumb-web.jpg',
          'web_large': 'https://picarto.tv/thumb-large.jpg',
          'mobile': 'https://picarto.tv/thumb-mobile.jpg',
          'tablet': 'https://picarto.tv/thumb-tablet.jpg',
        },
      },
    ], source);
    expect(entries.single.thumbnailUrl, 'https://picarto.tv/thumb-web.jpg');
    expect(entries.single.avatarUrl, 'https://picarto.tv/avatar.jpg');
    expect(entries.single.author, 'KDhynamo');
    expect(entries.single.isLive, isTrue);

    // HLS from Picarto's own channel detail shape.
    final Object? detail = {
      'channel': {'id': 7, 'title': 'Drawing live', 'private': false},
      'getMultiStreams': {
        'streams': [
          {
            'id': 1,
            'channelId': 7,
            'name': 'KDhynamo',
            'online': true,
            'stream_name': 'golive+KDhynamo',
          },
        ],
      },
      'getLoadBalancerUrl': {'url': 'https://edge1-us-miami.picarto.tv'},
    };
    expect(
      parsePicartoHlsUrl(detail),
      'https://edge1-us-miami.picarto.tv/stream/hls/'
      'golive%2BKDhynamo/index.m3u8',
    );
    final _Adapter adapter = _Adapter(200, jsonEncode(detail));
    expect(
      await resolvePicartoLiveUrl(
        'KDhynamo',
        dio: Dio()..httpClientAdapter = adapter,
      ),
      contains('/stream/hls/'),
    );
    expect(adapter.lastUri?.host, 'ptvintern.picarto.tv');
    // Private/offline: honest, never a fake mp4.
    await expectLater(
      resolvePicartoLiveUrl(
        'KDhynamo',
        dio: Dio()
          ..httpClientAdapter = _Adapter(
            200,
            jsonEncode({
              'channel': {'id': 7, 'private': true},
            }),
          ),
      ),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('private'),
        ),
      ),
    );
    expect(picartoChannelFromUrl('https://picarto.tv/KDhynamo'), 'KDhynamo');
    expect(picartoChannelFromUrl('https://picarto.tv/explore/stream'), isNull);

    final String widget = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    expect(widget, contains('resolvePicartoLiveUrl'));
    expect(widget, contains('streampopout'));
    expect(widget, contains('entry.avatarUrl'));
    expect(widget, contains('Icons.bookmark_border'));
    final String viewer = File(
      'lib/studio/widget/media_viewer.dart',
    ).readAsStringSync();
    expect(viewer, contains("'.m3u8'"));
    expect(viewer, contains('streampopout'));
  });
  test('§677 Streaming cards tablet 3 columns 16:9', () {
    expect(streamingCardGridLayout(1280).columns, 3);
    expect(streamingCardGridLayout(900).columns, 3);
    expect(streamingCardGridLayout(800).columns, 2);
    expect(streamingCardGridLayout(400).columns, 1);
    // Rectangular: wider than tall on tablet/phone.
    expect(streamingCardGridLayout(1280).aspectRatio, greaterThan(1));
    expect(streamingCardGridLayout(400).aspectRatio, greaterThan(1));
  });
  test('§677 Twitch guest: creator embed or Sign in', () async {
    const StreamingSource directory = StreamingSource(
      name: 'Twitch',
      kind: StreamingSourceKind.twitch,
      baseUrl: 'https://www.twitch.tv/directory',
    );
    final List<StreamingEntry> guest = await browseStreamingSource(directory);
    expect(guest.single.needsSignIn, isTrue);
    expect(guest.single.title, contains('Sign in to Twitch'));

    const StreamingSource creator = StreamingSource(
      name: 'somechannel',
      kind: StreamingSourceKind.twitch,
      baseUrl: 'https://www.twitch.tv/somechannel',
    );
    final List<StreamingEntry> channel = await browseStreamingSource(creator);
    expect(channel.single.needsSignIn, isFalse);
    expect(channel.single.author, 'somechannel');
    expect(twitchChannelFromUrl(channel.single.url), 'somechannel');
    expect(
      twitchEmbedUrl('somechannel'),
      'https://player.twitch.tv/?channel=somechannel'
      '&parent=net.e1547&muted=false',
    );
    expect(twitchChannelFromUrl('https://www.twitch.tv/directory'), isNull);
    final String viewer = File(
      'lib/studio/widget/media_viewer.dart',
    ).readAsStringSync();
    expect(viewer, contains('player.twitch.tv'));
  });
  test('§677 Kick guest: creator embed or Sign in', () async {
    const StreamingSource directory = StreamingSource(
      name: 'Kick',
      kind: StreamingSourceKind.kick,
      baseUrl: 'https://kick.com',
    );
    final List<StreamingEntry> guest = await browseStreamingSource(directory);
    expect(guest.single.needsSignIn, isTrue);
    expect(guest.single.title, contains('Sign in to Kick'));

    const StreamingSource creator = StreamingSource(
      name: 'somechannel',
      kind: StreamingSourceKind.kick,
      baseUrl: 'https://kick.com/somechannel',
    );
    final List<StreamingEntry> channel = await browseStreamingSource(creator);
    expect(channel.single.needsSignIn, isFalse);
    expect(kickChannelFromUrl(channel.single.url), 'somechannel');
    expect(kickEmbedUrl('somechannel'), 'https://player.kick.com/somechannel');
    expect(kickChannelFromUrl('https://kick.com'), isNull);
  });
  test('§677 YouTube guest: RSS/embed/API key, no placeholder', () async {
    const StreamingSource home = StreamingSource(
      name: 'YouTube',
      kind: StreamingSourceKind.youtube,
      baseUrl: 'https://www.youtube.com',
      categoryOverride: MultimediaSourceCategory.streaming,
    );
    final List<StreamingEntry> guest = await browseStreamingSource(home);
    expect(guest.single.needsSignIn, isTrue);
    expect(guest.single.title, contains('Add a YouTube creator'));

    const StreamingSource video = StreamingSource(
      name: 'Video',
      kind: StreamingSourceKind.youtube,
      baseUrl: 'https://www.youtube.com/watch?v=abc123',
      categoryOverride: MultimediaSourceCategory.streaming,
    );
    final List<StreamingEntry> embed = await browseStreamingSource(video);
    expect(embed.single.url, contains('youtube-nocookie.com/embed/abc123'));
    expect(embed.single.thumbnailUrl, contains('abc123'));

    // Channel RSS guest entries carry author + thumbnail.
    final _Adapter adapter = _Adapter(
      200,
      '<feed><title>Chan</title><entry><yt:videoId>xyz</yt:videoId>'
      '<title>Live soon</title><author><name>Chan</name></author>'
      '<link href="https://www.youtube.com/watch?v=xyz"/></entry></feed>',
    );
    const StreamingSource channel = StreamingSource(
      name: 'Chan',
      kind: StreamingSourceKind.youtube,
      baseUrl: 'https://www.youtube.com/feeds/videos.xml?channel_id=UC1',
      categoryOverride: MultimediaSourceCategory.streaming,
    );
    final List<StreamingEntry> rss = await browseStreamingSource(
      channel,
      dio: Dio()..httpClientAdapter = adapter,
    );
    expect(rss.single.author, 'Chan');
    expect(rss.single.thumbnailUrl, contains('xyz'));
  });
  test('§677 HentaiLa/Hanime guest episodes + preset URLs', () async {
    const StreamingSource hentaila = StreamingSource(
      name: 'HentaiLa',
      kind: StreamingSourceKind.hentaila,
      baseUrl: 'https://hentaila.com',
      nsfw: true,
    );
    final List<StreamingEntry> episodes = parseAdultEpisodeCards(
      '<a href="/ver/angel-blade-1"><img src="https://hentaila.com/'
      'uploads/portadas/1.jpg" alt="Angel Blade 1"></a>'
      '<a href="/ver/loli-example-1"><img alt="Loli Example 1"></a>',
      hentaila,
    );
    expect(episodes, hasLength(1));
    expect(episodes.single.url, 'https://hentaila.com/ver/angel-blade-1');
    expect(episodes.single.thumbnailUrl, contains('portadas'));
    expect(episodes.single.nsfw, isTrue);

    const StreamingSource hanime = StreamingSource(
      name: 'Hanime',
      kind: StreamingSourceKind.hanime,
      baseUrl: 'https://hanime.tv',
      nsfw: true,
    );
    final List<StreamingEntry> videos = parseAdultEpisodeCards(
      '<a href="/videos/hentai/some-title-1">'
      '<img src="https://hanime.tv/poster.jpg" alt="Some Title 1"></a>',
      hanime,
    );
    expect(videos.single.url, 'https://hanime.tv/videos/hentai/some-title-1');

    // §677 preset sweep: public sites prefilled editable;
    // own-server/self-hosted stay blank for the user URL.
    for (final StreamingPreset preset in streamingPresets) {
      if (preset.kind == StreamingSourceKind.hentaila) {
        expect(preset.defaultUrl, 'https://hentaila.com');
      }
      if (preset.kind == StreamingSourceKind.hanime) {
        expect(preset.defaultUrl, 'https://hanime.tv');
      }
    }
    final Set<String> publicNames = {
      'YouTube',
      'Bilibili',
      'Vimeo',
      'SoundCloud',
      'Bandcamp',
      'TikTok',
      'Dailymotion',
      'OK.ru',
      'Odysee',
      'Pornhub',
      'Hentai Haven',
      'Iwara',
    };
    for (final StreamingPreset preset in streamingPresets) {
      if (publicNames.contains(preset.name)) {
        expect(preset.defaultUrl, startsWith('https://'), reason: preset.name);
      }
    }
  });
  test('§677 Hentai Haven guest + favicon fallback', () {
    const StreamingSource haven = StreamingSource(
      name: 'Hentai Haven',
      kind: StreamingSourceKind.hentaiHaven,
      baseUrl: 'https://hentaihaven.xxx',
      nsfw: true,
    );
    final List<StreamingEntry> episodes = parseAdultEpisodeCards(
      '<a href="/watch/some-title-episode-1">'
      '<img src="https://hentaihaven.xxx/poster.jpg" '
      'alt="Some Title 1"></a>',
      haven,
    );
    expect(episodes.single.author, 'Hentai Haven');
    expect(episodes.single.url, contains('/watch/'));
    for (final StreamingPreset preset in streamingPresets) {
      if (preset.kind == StreamingSourceKind.hentaiHaven) {
        expect(preset.defaultUrl, 'https://hentaihaven.xxx');
      }
    }
    final String favicon = File(
      'lib/shared/widget/favicon.dart',
    ).readAsStringSync();
    expect(favicon, contains('networkFallback'));
    expect(favicon, contains('EaredAvatarPlaceholder'));
    expect(favicon, isNot(contains('Icons.public')));
    final String widget = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    expect(widget, contains('networkFallback: true'));
  });
  test('§677 AnimeAV1 episode resolves embed/HLS', () async {
    const StreamingSource source = StreamingSource(
      name: 'AnimeAV1',
      kind: StreamingSourceKind.animeav1,
      baseUrl: 'latest',
    );
    final List<StreamingEntry> latest = parseAnimeAv1Results({
      'data': [
        {
          'title': 'Some Anime',
          'slug': 'some-anime',
          'episode': 3,
          'poster': 'https://animeav1.com/poster.jpg',
        },
        {'title': 'Other Anime', 'slug': 'other-anime'},
      ],
    }, source);
    expect(latest.first.url, 'https://animeav1.com/ver/some-anime-3');
    expect(latest.first.isFolder, isFalse);
    expect(latest.last.isFolder, isTrue);

    final _Adapter embed = _Adapter(
      200,
      '<iframe src="https://player.example/embed/abc"></iframe>',
    );
    expect(
      await resolveAnimeAv1EpisodeUrl(
        latest.first.url,
        dio: Dio()..httpClientAdapter = embed,
      ),
      'https://player.example/embed/abc',
    );
    final _Adapter hls = _Adapter(
      200,
      'source: "https://cdn.example/stream/index.m3u8"',
    );
    expect(
      await resolveAnimeAv1EpisodeUrl(
        latest.first.url,
        dio: Dio()..httpClientAdapter = hls,
      ),
      contains('.m3u8'),
    );
    await expectLater(
      resolveAnimeAv1EpisodeUrl(
        latest.first.url,
        dio: Dio()..httpClientAdapter = _Adapter(200, '<html></html>'),
      ),
      throwsA(isA<StateError>()),
    );
  });
  test('§677 Komga is Gallery only, no Streaming preset', () {
    expect(
      streamingPresets.where(
        (preset) => preset.kind == StreamingSourceKind.komga,
      ),
      isEmpty,
    );
  });
  test('§677 Ampache/Subsonic/Navidrome are Music only', () {
    for (final StreamingPreset preset in streamingPresets) {
      if (const {
        StreamingSourceKind.ampache,
        StreamingSourceKind.subsonic,
        StreamingSourceKind.navidrome,
      }.contains(preset.kind)) {
        expect(preset.category, MultimediaSourceCategory.music);
      }
    }
  });
}
