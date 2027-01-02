import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

// §1416: Celestia Radio is a continuous station, so
// Multimedia Radio like PonyvilleFM — never Music
// catalogue nor Streaming mode. Guest only; stream
// URL exactly as Okami gave it (HTTP-only).
void main() {
  test('preset is Radio guest with stream URL and icon host', () {
    final presets = streamingPresets
        .where((preset) => preset.name == 'Celestia Radio')
        .toList();
    expect(presets, hasLength(1));
    final preset = presets.single;
    expect(preset.kind, StreamingSourceKind.radio);
    expect(preset.category, MultimediaSourceCategory.radio);
    expect(preset.authOptions, ['none']);
    expect(preset.nsfw, isFalse);
    expect(
      preset.defaultUrl,
      'http://celestia.aiverse.org:8000/radio.mp3',
    );
    expect(Uri.parse(preset.faviconUrl).host, 'celestia.aiverse.org');
    expect(
      streamingPresets.where(
        (preset) =>
            preset.name == 'Celestia Radio' &&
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
    expect(
      streamingPresets.any((p) => p.name == 'Brony Radio Germany'),
      isTrue,
    );
    expect(streamingPresets.any((p) => p.name == 'Pony.fm'), isTrue);
  });

  test('guest source browses as one honest audio entry', () async {
    const source = StreamingSource(
      name: 'Celestia Radio',
      kind: StreamingSourceKind.radio,
      baseUrl: 'http://celestia.aiverse.org:8000/radio.mp3',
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
