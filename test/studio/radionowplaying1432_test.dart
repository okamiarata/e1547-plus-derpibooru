import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1432 (Okami 2027-01-01 18:32 CST): every radio
/// carries its now-playing song info; song art when the
/// station publishes it, source icon when it does not.
void main() {
  test('§1432 metadata endpoints derive from mount shape', () {
    // AzuraCast mounts (PVFM Two/Luna/Mew Wave/Refuge).
    expect(
      radioMetadataEndpoints(
        'https://luna.ponyvillefm.com/listen/pvfm2/radio.mp3',
      ).first.url,
      'https://luna.ponyvillefm.com/api/nowplaying/pvfm2',
    );
    expect(
      radioMetadataEndpoints(
        'https://radio.furry-feline.com/listen/mewwaveradio/radio.opus',
      ).first.kind,
      'azuracast',
    );
    // laut.fm mounts (Senderjf/Furry Radio/Furries United).
    expect(
      radioMetadataEndpoints(
        'https://senderjf.stream.laut.fm/senderjf',
      ).first.url,
      'https://api.laut.fm/station/senderjf/current_song',
    );
    // Shoutcast mount (PowerPonies) tries stats first.
    expect(
      radioMetadataEndpoints(
        'http://powerponies.cz:8000/;stream.mp3',
      ).first.kind,
      'shoutcast',
    );
    // Icecast mounts (Germany/Celestia/Everhoof/Fluff…).
    expect(
      radioMetadataEndpoints(
        'https://radio.bronyradiogermany.com:8000/stream',
      ).first.url,
      'https://radio.bronyradiogermany.com:8000/status-json.xsl',
    );
    // Zeno directory page / LISTEN.moe: no invented leg
    // (ICY + gateway §693 respectively).
    expect(radioMetadataEndpoints('https://zeno.fm/radio/equestria/'), isEmpty);
    expect(radioMetadataEndpoints('https://listen.moe/fallback'), isEmpty);
    // Source icon fallback is the station favicon.
    expect(
      radioSourceIconUrl('https://diffusion.fluffradio.com/live.mp3'),
      'https://diffusion.fluffradio.com/favicon.ico',
    );
    expect(radioSourceIconUrl('not a url'), '');
  });

  test('§1432 parsers carry song and art, never fake one', () {
    final RadioNowPlayingInfo? azura = parseAzuraCastNowPlaying(
      '{"now_playing":{"song":{"title":"20% Cooler",'
      '"artist":"Archie","album":"x",'
      '"art":"https://luna.ponyvillefm.com/api/station/pvfm2/art/1.jpg"}}}',
    );
    expect(azura?.display, 'Archie - 20% Cooler');
    expect(azura?.coverUrl, contains('/art/1.jpg'));

    final RadioNowPlayingInfo? laut = parseLautNowPlaying(
      '{"title":"Song","artist":{"name":"Artist",'
      '"image":"https://api.laut.fm/artist.jpg"}}',
    );
    expect(laut?.display, 'Artist - Song');
    expect(laut?.coverUrl, 'https://api.laut.fm/artist.jpg');

    // Icecast picks the mount actually playing.
    final RadioNowPlayingInfo? ice = parseIcecastNowPlaying(
      '{"icestats":{"source":[ '
      '{"listenurl":"https://h:8000/other","title":"Wrong"},'
      '{"listenurl":"https://h:8000/stream","title":"Right - Song"}]}}',
      streamUrl: 'https://h:8000/stream',
    );
    expect(ice?.display, 'Right - Song');

    expect(parseShoutcastNowPlaying('{"songtitle":"A - B"}')?.display, 'A - B');
    expect(
      parseShoutcast7NowPlaying(
        '<html><body>1,1,10,100,1,128,Artist - Song, Live</body></html>',
      )?.display,
      'Artist - Song, Live',
    );
    // Empty/malformed payloads yield no song.
    expect(parseAzuraCastNowPlaying('{}'), isNull);
    expect(parseLautNowPlaying('nope'), isNull);
    expect(parseIcecastNowPlaying('{}', streamUrl: 'https://h/stream'), isNull);
  });

  test('§1432 poll sticks to the answering leg', () async {
    final List<String> asked = [];
    final Stream<RadioNowPlayingInfo> stream = radioNowPlayingStream(
      'https://senderjf.stream.laut.fm/senderjf',
      pollInterval: const Duration(milliseconds: 10),
      fetch: (url) async {
        asked.add(url);
        return '{"title":"Song","artist":{"name":"Artist","image":""}}';
      },
    );
    final RadioNowPlayingInfo info = await stream.first;
    expect(info.display, 'Artist - Song');
    expect(info.source, 'laut');
    expect(asked.first, contains('api.laut.fm'));
  });
}
