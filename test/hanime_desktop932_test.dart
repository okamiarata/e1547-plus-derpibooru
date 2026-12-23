import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §932 (Okami 2026-12-23 10:33 CST, §926+§928+§929
/// PC Hanime, Muramata-san no Aijou 3: «En hanime se
/// esta poniendo en pantalla completa el cuadrito de
/// advertising y no el video»): the fallback window
/// showed the ADVERTISEMENT / CLOSE AD box filling
/// the screen, then black, then the ad box centred.
/// Isolation only knew ads by src host, so a
/// same-page ad box could win the stage and a
/// role=dialog ad was exempt from hiding as a
/// visible dialog; the probe likewise aborted on
/// any visible dialog as a fake session-modal.
void main() {
  const String hanime =
      'https://hanime.tv/videos/hentai/muramata-san-no-aijou-3';
  const String haven = 'https://hentaihaven.xxx/watch/kakushi-dere/episode-1';

  test('§932 ad box is named by its own label, not only host', () {
    final String js = episodePlayerIsolationJs(hanime)!;
    expect(js, contains('function isAdBox'));
    expect(js, contains('advertisement|close ad|cerrar anuncio'));
    expect(js, contains('function inAdBox'));
    // Candidates inside an ad box never win the stage.
    expect(js, contains('if (inAdBox(el)) return false;'));
    // A playing ad is not playback, wherever it sits.
    expect(js, contains('!inAdBox(v)'));
  });

  test('§932 CLOSE AD is tapped and ad dialog never exempt', () {
    final String js = episodePlayerIsolationJs(hanime)!;
    expect(js, contains('function closeAds()'));
    expect(js, contains('close ad|cerrar anuncio'));
    expect(js, contains('closeAds();'));
    // §917 session dialog stays protected; §932 ad
    // dialog does not.
    expect(js, contains('if (isAdBox(d)) return false;'));
    expect(js, contains('visibleDialogIn'));
  });

  test('§932 poster still mandates over the ad', () {
    final String js = episodePlayerIsolationJs(hanime)!;
    // §921 guard intact: stage poster outside the box
    // blocks isolation and gets tapped.
    expect(js, contains('!box.contains(docPoster)'));
    expect(js, contains('clickPoster(docPoster)'));
    expect(desktopIntegratedKind(hanime), DesktopIntegratedKind.hanime);
  });

  test('§932 probe closes ad and only session modal aborts', () {
    expect(hanimeStreamProbeJs, contains('const closeAd'));
    expect(hanimeStreamProbeJs, contains('closeAd();'));
    expect(
      hanimeStreamProbeJs,
      contains('advertisement|close ad|cerrar anuncio'),
    );
    expect(hanimeStreamProbeJs, contains('error:session-modal'));
    expect(hanimeStreamProbeJs, contains("post('stream:'"));
  });

  test('§932 Haven sister dismisses CLOSE AD too', () {
    expect(hentaiHavenStreamProbeJs, contains('close ad|cerrar anuncio'));
    expect(desktopIntegratedKind(haven), DesktopIntegratedKind.hentaiHaven);
    // References stay references.
    expect(
      desktopIntegratedKind('https://www.twitch.tv/somechannel'),
      isNot(DesktopIntegratedKind.hanime),
    );
  });
}
