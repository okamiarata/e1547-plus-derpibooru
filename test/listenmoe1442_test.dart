import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

// §1442 (Okami 2027-01-02 01:55 CST): Listen Moe Jpop
// tampoco reproduce en Android. El preset §693 usa el
// mount MP3 oficial /fallback, que no parecía stream
// directo: el resolver lo sondeaba como página y
// esperaba el cuerpo audio/mpeg sin fin antes de
// reproducir. Los mounts oficiales de canal pasan
// directo, J-Pop y K-Pop, Opus y fallback.
void main() {
  test('§1442 mounts oficiales LISTEN.moe son stream directo', () async {
    for (final String url in [
      listenMoeJpop.streamUrl,
      listenMoeJpop.fallbackUrl,
      listenMoeKpop.streamUrl,
      listenMoeKpop.fallbackUrl,
    ]) {
      expect(radioUrlLooksLikeDirectStream(url), isTrue, reason: url);
      // Sin sonda: resuelve a sí mismo sin red.
      expect(await resolveRadioStreamUrl(url), url);
    }
    // La página de la estación no es stream.
    expect(radioUrlLooksLikeDirectStream('https://listen.moe/'), isFalse);
    expect(
      radioUrlLooksLikeDirectStream('https://example.net/fallback'),
      isFalse,
    );
  });

  test('§1442 presets Radio guest con mount directo', () {
    final presets = streamingPresets
        .where((p) => p.name.startsWith('LISTEN.moe'))
        .toList();
    expect(presets, hasLength(2));
    for (final preset in presets) {
      expect(preset.category, MultimediaSourceCategory.radio);
      expect(radioUrlLooksLikeDirectStream(preset.defaultUrl), isTrue);
    }
  });
}
