import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §898 (Okami 2026-12-21 21:14 CST, desktop §895):
/// «Anikoto tambien tiene problemas en su reproductor
/// de escritorio» — black stage in the app, the whole
/// watch page in the §852 window, then a black window
/// with the server picker floating. The episode page
/// names no stream; its megaplay embed is reached
/// through the site's guest AJAX chain and its
/// sources are encrypted, so the embed alone opens.
void main() {
  const String episode =
      'https://anikoto.cz/watch/i-m-dating-a-dark-summoner-3cccf/ep-2';

  test('§898 episode parts and watch-main identity', () {
    final parts = anikotoEpisodeParts(episode)!;
    expect(parts.host, 'anikoto.cz');
    expect(parts.episode, '2');
    expect(parts.type, 'sub');
    expect(anikotoEpisodeParts('$episode?type=dub')!.type, 'dub');
    // Anime page and watch rooms are not episodes.
    expect(anikotoEpisodeParts('https://anikoto.cz/watch/slug'), isNull);
    expect(anikotoEpisodeParts('https://anikoto.cz/watch2gether/abc'), isNull);
    final main = anikotoWatchMainFromHtml(
      '<div id="watch-main" class="layout-page-watchtv" '
      'data-id="9055" data-url="https://anikoto.cz/watch/x" '
      'data-ep-name="2" data-ep-type=""></div>',
    )!;
    expect(main.animeId, '9055');
    expect(main.episode, '2');
    expect(anikotoWatchMainFromHtml('<div></div>'), isNull);
  });

  test('§898 AJAX chain parses episode, server, embed', () {
    final String? ids = anikotoEpisodeIdsFromListData({
      'status': 200,
      'result':
          '<a href="#" data-id="135597" data-num="1" '
          'data-slug="1" data-ids="IDS-ONE"></a>'
          '<a href="#" data-id="135773" data-num="2" '
          'data-slug="2" data-ids="IDS-TWO"></a>',
    }, '2');
    expect(ids, 'IDS-TWO');
    expect(
      anikotoEpisodeListApiUrl('anikoto.cz', '9055'),
      'https://anikoto.cz/ajax/episode/list/9055',
    );
    expect(
      anikotoServerListApiUrl('anikoto.cz', 'IDS-TWO'),
      contains('/ajax/server/list?servers=IDS-TWO'),
    );

    // Server list as the site ships it: sub type with
    // Vidstream-2/HD-2/Vidstream-1, then dub. The
    // site default (Vidstream-1, Okami's capture)
    // wins inside the wanted type.
    final Map<String, Object?> servers = {
      'status': 200,
      'result':
          '<div class="servers">'
          '<div class="type" data-type="sub"><ul>'
          '<li data-ep-id="135773" data-link-id="SUB-V2">'
          'Vidstream-2</li>'
          '<li data-ep-id="135773" data-link-id="SUB-HD">'
          'HD-2</li>'
          '<li data-ep-id="135773" data-link-id="SUB-V1">'
          'Vidstream-1</li></ul></div>'
          '<div class="type" data-type="dub"><ul>'
          '<li data-ep-id="135773" data-link-id="DUB-V1">'
          'Vidstream-1</li></ul></div></div>',
    };
    expect(anikotoServerLinkIdFromListData(servers, 'sub'), 'SUB-V1');
    expect(anikotoServerLinkIdFromListData(servers, 'dub'), 'DUB-V1');
    expect(
      anikotoServerApiUrl('anikoto.cz', 'SUB-V1'),
      contains('/ajax/server?get=SUB-V1'),
    );

    expect(
      anikotoEmbedUrlFromServerData({
        'status': 200,
        'result': {
          'url': 'https://megaplay.buzz/videojs/stream/s-2/522581/sub',
          'skip_data': {
            'intro': [0, 0],
          },
        },
      }),
      'https://megaplay.buzz/videojs/stream/s-2/522581/sub',
    );
    // Bad status / ad host / non-https never resolve.
    expect(
      anikotoEmbedUrlFromServerData({'status': 500, 'result': 'x'}),
      isNull,
    );
    expect(
      anikotoEmbedUrlFromServerData({
        'status': 200,
        'result': {'url': 'https://stripchat.com/x'},
      }),
      isNull,
    );
  });

  test('§898 no fake integrated stream, window stays on player', () {
    // Encrypted megaplay sources: no episodeHtml
    // detour. §915 supersedes the null kind: the
    // episode integrates via its own player's probe,
    // window stays the fallback.
    expect(desktopIntegratedKind(episode), DesktopIntegratedKind.anikoto);
    // The resolved embed is already only the player;
    // clicks never navigate the window away from it.
    const String embed = 'https://megaplay.buzz/videojs/stream/s-2/522581/sub';
    expect(
      desktopEmbedNavigationAllowed(
        pageUrl: episode,
        launchUrl: embed,
        requestUrl: embed,
      ),
      isTrue,
    );
    expect(
      desktopEmbedNavigationAllowed(
        pageUrl: episode,
        launchUrl: embed,
        requestUrl: 'https://anikoto.cz/watch/other/ep-1',
      ),
      isFalse,
    );
    expect(
      embeddedNavigationAllowed(
        pageUrl: episode,
        requestUrl: embed,
        isMainFrame: true,
      ),
      isTrue,
    );
    // Isolation on the resolved embed nudges only;
    // it must not hide the player's own surface.
    final String js = episodePlayerIsolationJs(episode)!;
    expect(js, contains('megaplay\\.buzz|settlar\\.io'));
    expect(js, contains('embedTimer'));
    // Siblings keep the §897 poster-safe isolation.
    final String hanime = episodePlayerIsolationJs(
      'https://hanime.tv/videos/hentai/slug',
    )!;
    expect(hanime, contains('__fluffyPosterClicked'));
  });

  test('§898 Twitch token field is the renamed GraphQL field', () {
    // Okami 2026-12-21 21:18 CST: Twitch not embedded
    // either, window stable; Picarto the only perfect
    // one (reference pattern). playbackAccessToken no
    // longer exists on Query (verified live guest);
    // live/VOD fields are stream/videoPlaybackAccessToken.
    final String live =
        '${twitchGqlBody('https://www.twitch.tv/xqc')!['query']}';
    expect(live, contains('streamPlaybackAccessToken(channelName: "xqc"'));
    final String vod =
        '${twitchGqlBody('https://www.twitch.tv/videos/123456')!['query']}';
    expect(vod, contains('videoPlaybackAccessToken(id: "123456"'));
    final String? stream = twitchStreamFromGql('https://www.twitch.tv/xqc', {
      'data': {
        'streamPlaybackAccessToken': {'value': 'tok', 'signature': 'sig'},
      },
    });
    expect(stream, contains('usher.ttvnw.net/api/channel/hls/xqc.m3u8'));
    expect(stream, contains('sig=sig'));
  });
}
