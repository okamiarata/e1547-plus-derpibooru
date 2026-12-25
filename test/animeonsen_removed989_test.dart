import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§989 AnimeOnsen preset removed everywhere, anime stays', () {
    final onsen = streamingPresets.where((p) => p.name == 'AnimeOnsen');
    expect(onsen.length, 2);
    for (final preset in onsen) {
      expect(animeOnsenPresetRemoved(preset), isTrue);
    }
    for (final name in ['Anikoto', 'AniPM']) {
      final presets = streamingPresets.where((p) => p.name == name);
      expect(presets, isNotEmpty);
      for (final preset in presets) {
        expect(animeOnsenPresetRemoved(preset), isFalse);
      }
    }
    // AnimeFenix is investigation only, not added yet.
    expect(
      streamingPresets.where((p) => p.name.contains('AnimeFenix')),
      isEmpty,
    );
  });

  test('§989 saved AnimeOnsen hidden, Anikoto stays', () {
    final onsen = StreamingSource(
      name: 'AnimeOnsen',
      kind: StreamingSourceKind.animeonsen,
      baseUrl: 'https://www.animeonsen.xyz',
    );
    final anikoto = StreamingSource(
      name: 'Anikoto',
      kind: StreamingSourceKind.anikoto,
      baseUrl: 'https://anikoto.cz/latest-updated',
    );
    expect(animeOnsenSourceRemoved(onsen), isTrue);
    expect(animeOnsenSourceRemoved(anikoto), isFalse);
  });

  test('§989 home source never restores a removed AnimeOnsen row', () {
    final onsen = StreamingSource(
      id: 7,
      name: 'AnimeOnsen',
      kind: StreamingSourceKind.animeonsen,
      baseUrl: 'https://www.animeonsen.xyz',
      categoryOverride: MultimediaSourceCategory.streaming,
    );
    final anikoto = StreamingSource(
      id: 8,
      name: 'Anikoto',
      kind: StreamingSourceKind.anikoto,
      baseUrl: 'https://anikoto.cz/latest-updated',
      categoryOverride: MultimediaSourceCategory.streaming,
    );
    // all() hides AnimeOnsen, so home receives only
    // Anikoto even when the remembered row was AnimeOnsen.
    final visible = [
      for (final s in [onsen, anikoto])
        if (!animeOnsenSourceRemoved(s)) s,
    ];
    final home = streamingHomeSource(
      visible,
      streamingActiveSourceRow(onsen),
      hideNsfw: false,
    );
    expect(home?.name, 'Anikoto');
  });
}
