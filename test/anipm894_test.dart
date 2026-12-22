import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // §894 HAR anipm-open-episode (Okami 2026-12-21):
  // bootstrap/settlar/<routeId>?ep=<number>&lang=…&core=0
  // → settlar/session?selection=…&provider=anipm
  // &ep=<number>&channel=dub|subhard&telemetry=1
  // → embedUrl embed.settlar.io/embed/v1?t=…
  test('§894 episode parts from card and legacy links', () {
    final parts = aniPmEpisodeParts(
      'https://anipm.pk/anime/one-piece-1642?ep=24',
    );
    expect(parts?.routeId, 'one-piece-1642');
    expect(parts?.episode, 24);
    expect(parts?.lang, 'sub');
    expect(
      aniPmEpisodeParts(
        'https://anipm.pk/anime/beastars-1544/episode-3?lang=dub',
      )?.lang,
      'dub',
    );
    // Series page, watch room and saved ?ep=<token>
    // links name no number: they keep loading the
    // site page, which resolves its own token.
    expect(aniPmEpisodeParts('https://anipm.pk/anime/beastars-1544'), isNull);
    expect(aniPmEpisodeParts('https://anipm.pk/watch-together/abc123'), isNull);
    expect(
      aniPmEpisodeParts('https://anipm.pk/anime/one-piece-1642?ep=${'x' * 50}'),
      isNull,
    );
    expect(aniPmEpisodeParts('https://example.com/anime/x-1?ep=1'), isNull);
  });

  test('§894 bootstrap and session routes carry the HAR shape', () {
    expect(
      aniPmPlaybackBootstrapUrl(
        'https://anipm.pk/anime/one-piece-1642?ep=24&lang=dub',
      ),
      'https://anipm.pk/api/anime/playback-bootstrap'
      '/settlar/one-piece-1642?ep=24&lang=dub&core=0',
    );
    final String? session = aniPmSettlarSessionUrl(
      'https://anipm.pk/anime/one-piece-1642?ep=24',
      {'settlarSelection': 'sel', 'effectiveLanguage': 'sub'},
    );
    final Uri uri = Uri.parse(session!);
    expect(uri.path, '/api/anime/settlar/session');
    expect(uri.queryParameters['selection'], 'sel');
    expect(uri.queryParameters['provider'], 'anipm');
    expect(uri.queryParameters['ep'], '24');
    // HAR switch to sub asks channel=subhard; dub
    // asks channel=dub, by effective language.
    expect(uri.queryParameters['channel'], 'subhard');
    expect(uri.queryParameters['telemetry'], '1');
    final String? dubSession = aniPmSettlarSessionUrl(
      'https://anipm.pk/anime/one-piece-1642?ep=24',
      {'settlarSelection': 'sel', 'effectiveLanguage': 'dub'},
    );
    expect(Uri.parse(dubSession!).queryParameters['channel'], 'dub');
    // No selection, no session route: page fallback.
    expect(
      aniPmSettlarSessionUrl('https://anipm.pk/anime/one-piece-1642?ep=24', {
        'effectiveLanguage': 'sub',
      }),
      isNull,
    );
  });

  test('§894 only the settlar embed is accepted from session', () {
    expect(
      aniPmEmbedUrlFromSession({
        'embedUrl': 'https://embed.settlar.io/embed/v1?t=abc',
      }),
      'https://embed.settlar.io/embed/v1?t=abc',
    );
    expect(
      aniPmEmbedUrlFromSession({'embedUrl': 'https://example.com/embed/v1'}),
      isNull,
    );
    expect(aniPmEmbedUrlFromSession({'provider': 'anipm'}), isNull);
    expect(aniPmEmbedUrlFromSession(null), isNull);
  });
}
