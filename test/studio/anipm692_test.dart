import 'package:e1547/shared/data/video_embed.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

// §692 (Okami 2026-12-18 09:53 CST): AniPM (anipm.pk)
// as the last anime option, after Anikoto (§691) and
// the AnimeOnsen backup. Guest home/anime/episode
// verified live; no API key exists to ask for.
void main() {
  bool has(String name, MultimediaSourceCategory category) =>
      streamingPresets.any((p) => p.name == name && p.category == category);

  test('§692 AniPM presets Video + Streaming, guest, no API key', () {
    expect(has('AniPM', MultimediaSourceCategory.video), isTrue);
    expect(has('AniPM', MultimediaSourceCategory.streaming), isTrue);
    // Siblings stay: Anikoto first, AnimeOnsen backup.
    expect(has('Anikoto', MultimediaSourceCategory.streaming), isTrue);
    expect(has('AnimeOnsen', MultimediaSourceCategory.streaming), isTrue);
    for (final StreamingPreset preset in streamingPresets.where(
      (p) => p.kind == StreamingSourceKind.anipm,
    )) {
      expect(preset.nsfw, isFalse);
      expect(preset.defaultUrl, 'https://anipm.pk');
      expect(preset.authOptions, contains('none'));
      expect(preset.authOptions, contains('web'));
      expect(preset.authOptions, isNot(contains('api-key')));
      expect(Uri.parse(preset.faviconUrl).host, 'anipm.pk');
      expect(
        preset.videoCompatibleStreaming,
        preset.category == MultimediaSourceCategory.streaming,
      );
    }
  });

  const StreamingSource anipm = StreamingSource(
    name: 'AniPM',
    kind: StreamingSourceKind.anipm,
    baseUrl: 'https://anipm.pk',
  );

  test('§692 AniPM cards: folder, episode, SUB/DUB badges', () {
    final List<StreamingEntry> entries = parseAniPmCards('''
      <a href="/anime/one-piece-1642-njqldb" title="One Piece">
        <img src="https://cdn.example/op.jpg"><span>SUB</span><span>DUB</span>
      </a>
      <a href="/anime/one-piece-1642-njqldb/episode-1100">
        <img data-src="https://cdn.example/ep.jpg">
      </a>
      <a href="/anime/frieren-999-abc123"></a>
      <a href="/manga/one-piece" title="Manga">x</a>
      <a href="https://other.example/anime/fake-1" title="Fake">x</a>
    ''', anipm);
    expect(entries, hasLength(3));
    expect(entries.first.url, 'https://anipm.pk/anime/one-piece-1642-njqldb');
    expect(entries.first.isFolder, isTrue);
    expect(entries.first.category, 'SUB / DUB');
    expect(entries.first.thumbnailUrl, 'https://cdn.example/op.jpg');
    expect(entries[1].isFolder, isFalse);
    expect(entries[1].title, contains('Episode 1100'));
    // Slug fallback drops the trailing site ids.
    expect(entries.last.title, 'frieren');
    expect(isEpisodePageUrl(entries[1].url), isTrue);
    expect(isEmbedPlayerUrl(entries[1].url), isTrue);
    expect(embeddedPlayerUrlFor(entries[1].url), entries[1].url);
    expect(
      isEpisodePageUrl('https://anipm.pk/anime/one-piece-1642-njqldb?ep=1'),
      isTrue,
    );
    expect(
      isEpisodePageUrl('https://anipm.pk/anime/one-piece-1642-njqldb'),
      isFalse,
    );
    expect(streamingGuestAllowed(anipm), isTrue);
  });
}
