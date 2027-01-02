import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

// §1424: Mew Wave Radio (radio.furry-feline.com) is a
// continuous furry web-radio station (Furry Feline
// Creatives, original music 24/7 on AzuraCast), so
// Multimedia Radio like PonyvilleFM/Everhoof — never
// Music catalogue nor Streaming mode. Guest only;
// official opus mount preloaded.
void main() {
  test('preset is Radio guest with stream URL and icon host', () {
    final presets = streamingPresets
        .where((preset) => preset.name == 'Mew Wave Radio')
        .toList();
    expect(presets, hasLength(1));
    final preset = presets.single;
    expect(preset.kind, StreamingSourceKind.radio);
    expect(preset.category, MultimediaSourceCategory.radio);
    expect(preset.authOptions, ['none']);
    expect(preset.nsfw, isFalse);
    expect(
      preset.defaultUrl,
      'https://radio.furry-feline.com/listen/mewwaveradio/radio.opus',
    );
    expect(Uri.parse(preset.faviconUrl).host, 'radio.furry-feline.com');
    expect(
      streamingPresets.where(
        (preset) =>
            preset.name == 'Mew Wave Radio' &&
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
    expect(streamingPresets.any((p) => p.name == 'Senderjf Radio'), isTrue);
    expect(streamingPresets.any((p) => p.name == 'Radio Equestria'), isTrue);
    expect(streamingPresets.any((p) => p.name == 'Everhoof'), isTrue);
    expect(streamingPresets.any((p) => p.name == 'Pony.fm'), isTrue);
  });

  test('guest source menu has Bookmarks, no fake Hot', () {
    const source = StreamingSource(
      name: 'Mew Wave Radio',
      kind: StreamingSourceKind.radio,
      baseUrl: 'https://radio.furry-feline.com/listen/mewwaveradio/radio.opus',
    );
    expect(source.category, MultimediaSourceCategory.radio);
    expect(streamingGuestAllowed(source), isTrue);
    final menu = streamingMenuFor(source).map((item) => item.label).toList();
    expect(menu, contains('Bookmarks'));
    expect(menu, isNot(contains('Hot')));
  });
}
