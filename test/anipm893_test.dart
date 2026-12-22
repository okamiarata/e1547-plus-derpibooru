import 'package:e1547/shared/data/video_embed.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const StreamingSource anipm = StreamingSource(
    name: 'AniPM',
    kind: StreamingSourceKind.anipm,
    baseUrl: 'https://anipm.pk',
  );

  test('§893 ep is the episode number, never the routeId token', () {
    // HAR shape: episode routeId is a 49-char opaque id;
    // playback-bootstrap carries ep=<number>.
    final List<StreamingEntry> episodes = parseAniPmEpisodes(
      {
        'id': 1544,
        'title': 'Beastars',
        'episodes': [
          {
            'number': 1,
            'routeId': 'x' * 49,
            'embedId': 'y' * 20,
            'sub': true,
            'dub': true,
          },
          {'number': 12, 'routeId': 'z' * 49, 'sub': true},
        ],
      },
      anipm,
      'beastars-1544',
    );
    expect(episodes.first.url, 'https://anipm.pk/anime/beastars-1544?ep=1');
    expect(episodes.last.url, 'https://anipm.pk/anime/beastars-1544?ep=12');
    expect(isEpisodePageUrl(episodes.first.url), isTrue);
  });

  test('§893 legacy /episode-<n> saved link normalizes', () {
    expect(
      embeddedPlayerUrlFor('https://anipm.pk/anime/beastars-1544/episode-3'),
      'https://anipm.pk/anime/beastars-1544?ep=3',
    );
    expect(
      embeddedPlayerUrlFor('https://anipm.pk/anime/beastars-1544?ep=3'),
      'https://anipm.pk/anime/beastars-1544?ep=3',
    );
  });
}
