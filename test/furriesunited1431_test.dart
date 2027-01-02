import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

// §1431: Furries United Germany (laut.fm) is a
// continuous German furry dance web-radio station,
// so Multimedia Radio like Furry Radio/Senderjf —
// never Music catalogue nor Streaming mode. Guest
// only; stable mount preloaded, no autoplay query.
void main() {
  test('preset is Radio guest with stable URL and icon host', () {
    final presets = streamingPresets
        .where((preset) => preset.name == 'Furries United Germany')
        .toList();
    expect(presets, hasLength(1));
    final preset = presets.single;
    expect(preset.kind, StreamingSourceKind.radio);
    expect(preset.category, MultimediaSourceCategory.radio);
    expect(preset.authOptions, ['none']);
    expect(preset.nsfw, isFalse);
    expect(
      preset.defaultUrl,
      'https://furries-united-germany.stream.laut.fm/furries-united-germany',
    );
    expect(Uri.parse(preset.defaultUrl).hasQuery, isFalse);
    expect(
      Uri.parse(preset.faviconUrl).host,
      'furries-united-germany.stream.laut.fm',
    );
    expect(
      streamingPresets.where(
        (preset) =>
            preset.name == 'Furries United Germany' &&
            preset.category != MultimediaSourceCategory.radio,
      ),
      isEmpty,
    );
    expect(multimediaModeCategories, contains(MultimediaSourceCategory.radio));
    expect(
      streamingModeCategories,
      isNot(contains(MultimediaSourceCategory.radio)),
    );
    expect(streamingPresets.any((p) => p.name == 'Furry Radio'), isTrue);
    expect(streamingPresets.any((p) => p.name == 'Senderjf Radio'), isTrue);
    expect(streamingPresets.any((p) => p.name == 'Pony.fm'), isTrue);
  });

  test('guest source menu has Bookmarks, no fake Hot', () {
    const source = StreamingSource(
      name: 'Furries United Germany',
      kind: StreamingSourceKind.radio,
      baseUrl:
          'https://furries-united-germany.stream.laut.fm/furries-united-germany',
    );
    expect(source.category, MultimediaSourceCategory.radio);
    expect(streamingGuestAllowed(source), isTrue);
    final menu = streamingMenuFor(source).map((item) => item.label).toList();
    expect(menu, contains('Bookmarks'));
    expect(menu, isNot(contains('Hot')));
  });
}
