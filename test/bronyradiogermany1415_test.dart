import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

// §1415: Brony Radio Germany is a continuous Icecast
// station, so Multimedia Radio like PonyvilleFM —
// never Music catalogue nor Streaming mode. Guest
// only; the HTTP-only Mobile mount is not preloaded.
void main() {
  test('presets are Radio guest with stream URL and icon host', () {
    final presets = streamingPresets
        .where((preset) => preset.name.startsWith('Brony Radio Germany'))
        .toList();
    expect(presets.map((preset) => preset.name), [
      'Brony Radio Germany',
      'Brony Radio Germany DayDJ',
    ]);
    expect(
      presets.first.defaultUrl,
      'https://radio.bronyradiogermany.com:8000/stream',
    );
    expect(
      presets.last.defaultUrl,
      'https://radio.bronyradiogermany.com:8006/daydj',
    );
    for (final preset in presets) {
      expect(preset.kind, StreamingSourceKind.radio);
      expect(preset.category, MultimediaSourceCategory.radio);
      expect(preset.authOptions, ['none']);
      expect(preset.nsfw, isFalse);
      expect(Uri.parse(preset.faviconUrl).host, 'radio.bronyradiogermany.com');
      expect(preset.defaultUrl, isNot(contains('/mobile')));
    }
    expect(
      streamingPresets.where(
        (preset) =>
            preset.name.startsWith('Brony Radio Germany') &&
            preset.category != MultimediaSourceCategory.radio,
      ),
      isEmpty,
    );
    expect(multimediaModeCategories, contains(MultimediaSourceCategory.radio));
    expect(
      streamingModeCategories,
      isNot(contains(MultimediaSourceCategory.radio)),
    );
    // Siblings stay.
    expect(streamingPresets.any((p) => p.name == 'PonyvilleFM One'), isTrue);
    expect(streamingPresets.any((p) => p.name == 'Luna Radio'), isTrue);
    expect(streamingPresets.any((p) => p.name == 'Pony.fm'), isTrue);
  });

  test('guest source browses as one honest audio entry', () async {
    const source = StreamingSource(
      name: 'Brony Radio Germany',
      kind: StreamingSourceKind.radio,
      baseUrl: 'https://radio.bronyradiogermany.com:8000/stream',
    );
    expect(source.category, MultimediaSourceCategory.radio);
    expect(streamingGuestAllowed(source), isTrue);
    final entries = await browseStreamingSource(source);
    expect(entries, hasLength(1));
    expect(entries.single.mediaKind, PlaylistMediaKind.audio);
    expect(entries.single.nsfw, isFalse);
    final menu = streamingMenuFor(source).map((item) => item.label).toList();
    expect(menu, contains('Bookmarks'));
    expect(menu, isNot(contains('Hot')));
  });
}
