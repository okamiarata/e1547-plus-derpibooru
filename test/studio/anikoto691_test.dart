import 'package:e1547/shared/data/video_embed.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

// §691 (Okami 2026-12-18 09:14 CST): instead of AnimeAV1,
// Anikoto (subtitles in many languages, English dub);
// 09:15 CST AnimeOnsen as backup if Anikoto fails.
// Remove/stay: AnimeAV1 presets/defaults go, a saved
// AnimeAV1 account and its episode pages stay working.
void main() {
  bool has(String name, MultimediaSourceCategory category) =>
      streamingPresets.any((p) => p.name == name && p.category == category);

  test('§691 Anikoto + AnimeOnsen presets, no AnimeAV1 preset', () {
    expect(has('Anikoto', MultimediaSourceCategory.video), isTrue);
    expect(has('Anikoto', MultimediaSourceCategory.streaming), isTrue);
    expect(has('AnimeOnsen', MultimediaSourceCategory.video), isTrue);
    expect(has('AnimeOnsen', MultimediaSourceCategory.streaming), isTrue);
    expect(
      streamingPresets.where(
        (p) =>
            p.kind == StreamingSourceKind.animeav1 ||
            p.name.contains('AnimeAV1') ||
            p.defaultUrl.contains('animeav1'),
      ),
      isEmpty,
    );
    for (final StreamingPreset preset in streamingPresets.where(
      (p) =>
          p.kind == StreamingSourceKind.anikoto ||
          p.kind == StreamingSourceKind.animeonsen,
    )) {
      expect(preset.nsfw, isFalse, reason: preset.name);
      expect(preset.authOptions, contains('none'), reason: preset.name);
      expect(
        preset.authOptions,
        isNot(contains('api-key')),
        reason: preset.name,
      );
      expect(Uri.parse(preset.faviconUrl).host, isNotEmpty);
      expect(
        preset.videoCompatibleStreaming,
        preset.category == MultimediaSourceCategory.streaming,
      );
    }
    expect(
      streamingPresets
          .firstWhere((p) => p.kind == StreamingSourceKind.anikoto)
          .defaultUrl,
      'https://anikototv.bz/home',
    );
  });

  test('§691 saved AnimeAV1 account still loads, no crash', () {
    final StreamingSource saved = StreamingSource.fromRow({
      'id': 9,
      'name': 'AnimeAV1',
      'kind': 'animeav1',
      'base_url': 'latest',
      'username': '',
      'secret': '',
      'auth_kind': 'none',
      'nsfw': 0,
      'category': '',
    });
    expect(saved.category, MultimediaSourceCategory.video);
    expect(streamingPreset(saved.kind).kind, StreamingSourceKind.custom);
    expect(streamingGuestAllowed(saved), isTrue);
    // Watch Later episode pages still open embedded.
    expect(isEpisodePageUrl('https://animeav1.com/ver/serie-3'), isTrue);
  });

  const StreamingSource anikoto = StreamingSource(
    name: 'Anikoto',
    kind: StreamingSourceKind.anikoto,
    baseUrl: 'https://anikototv.bz/home',
  );

  test('§691 Anikoto cards: episode, folder, SUB/DUB badges', () {
    final List<StreamingEntry> entries = parseAnikotoCards('''
      <a href="/watch/one-piece-abc12/ep-1100" title="One Piece">
        <img src="https://cdn.example/op.jpg"><span>SUB</span><span>DUB</span>
      </a>
      <a href="/watch/frieren-xy9z" title="Frieren">
        <img data-src="https://cdn.example/fr.jpg"><span>SUB</span>
      </a>
      <a href="/community/post/1" title="Poll">x</a>
    ''', anikoto);
    expect(entries, hasLength(2));
    expect(
      entries.first.url,
      'https://anikototv.bz/watch/one-piece-abc12/ep-1100',
    );
    expect(entries.first.isFolder, isFalse);
    expect(entries.first.title, contains('Episode 1100'));
    expect(entries.first.category, 'SUB / DUB');
    expect(entries.first.thumbnailUrl, 'https://cdn.example/op.jpg');
    expect(entries.last.isFolder, isTrue);
    expect(entries.last.category, 'SUB');
    expect(isEpisodePageUrl(entries.first.url), isTrue);
    expect(isEmbedPlayerUrl(entries.first.url), isTrue);
    expect(embeddedPlayerUrlFor(entries.first.url), entries.first.url);
    expect(streamingGuestAllowed(anikoto), isTrue);
  });

  test('§691 AnimeOnsen backup cards + embedded episode', () {
    const StreamingSource onsen = StreamingSource(
      name: 'AnimeOnsen',
      kind: StreamingSourceKind.animeonsen,
      baseUrl: 'https://www.animeonsen.xyz',
    );
    final List<StreamingEntry> entries = parseAnimeOnsenCards('''
      <a href="/details/frieren" title="Frieren">
        <img src="https://cdn.example/fr.jpg"></a>
      <a href="/watch/frieren/1" title="Frieren Episode 1"></a>
    ''', onsen);
    expect(entries, hasLength(2));
    expect(entries.first.isFolder, isTrue);
    expect(entries.last.isFolder, isFalse);
    expect(isEpisodePageUrl(entries.last.url), isTrue);
    expect(isEpisodePageUrl('https://www.animeonsen.xyz'), isTrue);
    expect(streamingGuestAllowed(onsen), isTrue);
  });
}
