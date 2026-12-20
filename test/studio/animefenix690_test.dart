import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

// §690 (Okami 2026-12-18 09:05 CST): AnimeFenix is no
// longer active — remove it from the app. Remove/stay
// pair: presets/defaults go; a saved account row stays.
// (§691 later replaced AnimeAV1 with Anikoto.)
void main() {
  test('§690 no AnimeFenix preset in any section or default', () {
    expect(
      streamingPresets.where(
        (p) =>
            p.kind == StreamingSourceKind.animefenix ||
            p.name.toLowerCase().contains('fenix') ||
            p.defaultUrl.contains('fenix'),
      ),
      isEmpty,
    );
    bool has(String name, MultimediaSourceCategory category) =>
        streamingPresets.any((p) => p.name == name && p.category == category);
    expect(has('Anikoto', MultimediaSourceCategory.video), isTrue);
    expect(has('Anikoto', MultimediaSourceCategory.streaming), isTrue);
  });

  // §690 (Okami tablet 2026-12-18 09:09 CST): the Anime
  // preset row and Add account header crashed RangeError
  // when a defaultUrl was the term 'latest', no host.
  test('§690 preset favicon urls are real hosts or empty', () {
    for (final StreamingPreset preset in streamingPresets) {
      final String url = preset.faviconUrl;
      expect(
        url.isEmpty || (Uri.tryParse(url)?.host.isNotEmpty ?? false),
        isTrue,
        reason: preset.name,
      );
    }
    final StreamingPreset anikoto = streamingPresets.firstWhere(
      (p) => p.kind == StreamingSourceKind.anikoto,
    );
    expect(anikoto.faviconUrl, 'https://anikoto.cz/latest-updated');
  });

  test('§690 saved AnimeFenix account still loads, no crash', () {
    // Row as saved before §690, with its stored category.
    final StreamingSource saved = StreamingSource.fromRow({
      'id': 7,
      'name': 'AnimeFenix',
      'kind': 'animefenix',
      'base_url': 'https://example.invalid',
      'username': '',
      'secret': '',
      'auth_kind': 'none',
      'nsfw': 0,
      'category': 'streaming',
    });
    expect(saved.name, 'AnimeFenix');
    expect(saved.category, MultimediaSourceCategory.streaming);
    // Preset lookup is total now: fallback, never throws.
    expect(streamingPreset(saved.kind).kind, StreamingSourceKind.custom);
    expect(streamingGuestAllowed(saved), isTrue);
    expect(
      const StreamingEntry(
        title: 'Ep 1',
        url: 'https://example.invalid/1',
      ).exportBody(source: saved),
      contains('AnimeFenix'),
    );
    // Older row without the category column keeps Video.
    final StreamingSource legacy = StreamingSource.fromRow({
      'name': 'AnimeFenix',
      'kind': 'animefenix',
      'base_url': 'https://example.invalid',
      'category': '',
    });
    expect(legacy.category, MultimediaSourceCategory.video);
  });
}
