import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

// §1421: Senderjf Radio (laut.fm) is a continuous
// German brony web-radio station, so Multimedia
// Radio like PonyvilleFM/Everhoof — never Music
// catalogue nor Streaming mode. Guest only; stable
// mount preloaded, temporary uuid query never stored.
void main() {
  test('preset is Radio guest with stable URL and icon host', () {
    final presets = streamingPresets
        .where((preset) => preset.name == 'Senderjf Radio')
        .toList();
    expect(presets, hasLength(1));
    final preset = presets.single;
    expect(preset.kind, StreamingSourceKind.radio);
    expect(preset.category, MultimediaSourceCategory.radio);
    expect(preset.authOptions, ['none']);
    expect(preset.nsfw, isFalse);
    expect(preset.defaultUrl, 'https://senderjf.stream.laut.fm/senderjf');
    expect(Uri.parse(preset.defaultUrl).hasQuery, isFalse);
    expect(Uri.parse(preset.faviconUrl).host, 'senderjf.stream.laut.fm');
    expect(
      streamingPresets.where(
        (preset) =>
            preset.name == 'Senderjf Radio' &&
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
    expect(streamingPresets.any((p) => p.name == 'Radio Equestria'), isTrue);
    expect(streamingPresets.any((p) => p.name == 'Radio Brony'), isTrue);
    expect(streamingPresets.any((p) => p.name == 'PowerPonies Radio'), isTrue);
    expect(streamingPresets.any((p) => p.name == 'Everhoof'), isTrue);
    expect(streamingPresets.any((p) => p.name == 'Pony.fm'), isTrue);
  });

  test('guest source menu has Bookmarks, no fake Hot', () {
    const source = StreamingSource(
      name: 'Senderjf Radio',
      kind: StreamingSourceKind.radio,
      baseUrl: 'https://senderjf.stream.laut.fm/senderjf',
    );
    expect(source.category, MultimediaSourceCategory.radio);
    expect(streamingGuestAllowed(source), isTrue);
    final menu = streamingMenuFor(source).map((item) => item.label).toList();
    expect(menu, contains('Bookmarks'));
    expect(menu, isNot(contains('Hot')));
  });
}
