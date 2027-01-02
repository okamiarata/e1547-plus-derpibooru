import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

// §1425: Furry Radio (laut.fm/furryradio) is a
// continuous German furry web-radio station, so
// Multimedia Radio like Senderjf/Mew Wave — never
// Music catalogue nor Streaming mode. Guest only;
// stable mount preloaded, no temporary query.
void main() {
  test('preset is Radio guest with stable URL and icon host', () {
    final presets = streamingPresets
        .where((preset) => preset.name == 'Furry Radio')
        .toList();
    expect(presets, hasLength(1));
    final preset = presets.single;
    expect(preset.kind, StreamingSourceKind.radio);
    expect(preset.category, MultimediaSourceCategory.radio);
    expect(preset.authOptions, ['none']);
    expect(preset.nsfw, isFalse);
    expect(preset.defaultUrl, 'https://furryradio.stream.laut.fm/furryradio');
    expect(Uri.parse(preset.defaultUrl).hasQuery, isFalse);
    expect(Uri.parse(preset.faviconUrl).host, 'furryradio.stream.laut.fm');
    expect(
      streamingPresets.where(
        (preset) =>
            preset.name == 'Furry Radio' &&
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
    expect(streamingPresets.any((p) => p.name == 'Senderjf Radio'), isTrue);
    expect(streamingPresets.any((p) => p.name == 'Mew Wave Radio'), isTrue);
    expect(streamingPresets.any((p) => p.name == 'PonyvilleFM One'), isTrue);
    expect(streamingPresets.any((p) => p.name == 'Pony.fm'), isTrue);
  });

  test('guest source menu has Bookmarks, no fake Hot', () {
    const source = StreamingSource(
      name: 'Furry Radio',
      kind: StreamingSourceKind.radio,
      baseUrl: 'https://furryradio.stream.laut.fm/furryradio',
    );
    expect(source.category, MultimediaSourceCategory.radio);
    expect(streamingGuestAllowed(source), isTrue);
    final menu = streamingMenuFor(source).map((item) => item.label).toList();
    expect(menu, contains('Bookmarks'));
    expect(menu, isNot(contains('Hot')));
  });
}
