import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

// §1420: Radio Equestria (zeno.fm/radio/equestria)
// is a continuous MLP-themed brony web-radio
// station, so Multimedia Radio like
// PonyvilleFM/Everhoof — never Music catalogue nor
// Streaming mode. Guest only; official Zeno page
// preloaded, public stream mount resolved at browse.
void main() {
  test('preset is Radio guest with page URL and icon host', () {
    final presets = streamingPresets
        .where((preset) => preset.name == 'Radio Equestria')
        .toList();
    expect(presets, hasLength(1));
    final preset = presets.single;
    expect(preset.kind, StreamingSourceKind.radio);
    expect(preset.category, MultimediaSourceCategory.radio);
    expect(preset.authOptions, ['none']);
    expect(preset.nsfw, isFalse);
    expect(preset.defaultUrl, 'https://zeno.fm/radio/equestria/');
    expect(Uri.parse(preset.faviconUrl).host, 'zeno.fm');
    expect(
      streamingPresets.where(
        (preset) =>
            preset.name == 'Radio Equestria' &&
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
    expect(streamingPresets.any((p) => p.name == 'Radio Brony'), isTrue);
    expect(streamingPresets.any((p) => p.name == 'PowerPonies Radio'), isTrue);
    expect(streamingPresets.any((p) => p.name == 'Everhoof'), isTrue);
    expect(streamingPresets.any((p) => p.name == 'Pony.fm'), isTrue);
  });

  test('zeno mount parser reads public stream, never invents', () {
    expect(
      zenoRadioStreamUrl(r'{"stream":"https:\/\/stream.zeno.fm\/abc123def"}'),
      'https://stream.zeno.fm/abc123def',
    );
    expect(
      zenoRadioStreamUrl('src="https://stream-57.zeno.fm/xyz789?zs=a"'),
      'https://stream-57.zeno.fm/xyz789',
    );
    expect(zenoRadioStreamUrl('<html>no mount here</html>'), isNull);
  });

  test('guest source browses as one honest audio entry', () async {
    const source = StreamingSource(
      name: 'Radio Equestria',
      kind: StreamingSourceKind.radio,
      baseUrl: 'https://zeno.fm/radio/equestria/',
    );
    expect(source.category, MultimediaSourceCategory.radio);
    expect(streamingGuestAllowed(source), isTrue);
    final menu = streamingMenuFor(source).map((item) => item.label).toList();
    expect(menu, contains('Bookmarks'));
    expect(menu, isNot(contains('Hot')));
  });
}
