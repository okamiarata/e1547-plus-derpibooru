import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

// §1419: Radio Brony (radiobrony.fr) is a continuous
// French brony web-radio station; archived 2024 but
// its playlist keeps streaming on radiobrony.live, so
// Multimedia Radio like PonyvilleFM/Everhoof — never
// Music catalogue nor Streaming mode. Guest only;
// verified HTTPS MP3 128 mount.
void main() {
  test('preset is Radio guest with stream URL and icon host', () {
    final presets = streamingPresets
        .where((preset) => preset.name == 'Radio Brony')
        .toList();
    expect(presets, hasLength(1));
    final preset = presets.single;
    expect(preset.kind, StreamingSourceKind.radio);
    expect(preset.category, MultimediaSourceCategory.radio);
    expect(preset.authOptions, ['none']);
    expect(preset.nsfw, isFalse);
    expect(preset.defaultUrl, 'https://radiobrony.live/mp3');
    expect(Uri.parse(preset.faviconUrl).host, 'radiobrony.live');
    expect(
      streamingPresets.where(
        (preset) =>
            preset.name == 'Radio Brony' &&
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
    expect(streamingPresets.any((p) => p.name == 'PowerPonies Radio'), isTrue);
    expect(streamingPresets.any((p) => p.name == 'Everhoof'), isTrue);
    expect(streamingPresets.any((p) => p.name == 'Pony.fm'), isTrue);
  });

  test('guest source browses as one honest audio entry', () async {
    const source = StreamingSource(
      name: 'Radio Brony',
      kind: StreamingSourceKind.radio,
      baseUrl: 'https://radiobrony.live/mp3',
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
