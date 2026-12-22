import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §921 (Okami 2026-12-22 10:14 CST, §918 desktop PC:
/// «Hanime aparece asi» — uniform grey §852 window, no
/// poster, no player, page title never set): isolation
/// could strand that blank stage. A large early
/// candidate won the box before HTVPlayer mounted, the
/// real poster sat in a hidden sibling, posterVisible
/// read false because isolation hid it, and the timer
/// counted «poster clicked and gone» as started and
/// stopped. A hidden dialog wrapper likewise stayed
/// visible painting its grey backdrop, and the §917
/// probe aborted on any role=dialog in the DOM,
/// visible or not.
void main() {
  const String hanime =
      'https://hanime.tv/videos/hentai/muramata-san-no-aijou-1';

  test('§921 stage poster outside the box blocks isolation', () {
    final String js = episodePlayerIsolationJs(hanime)!;
    expect(js, contains('docPoster'));
    expect(js, contains('!box.contains(docPoster)'));
    expect(js, contains('restoreHidden()'));
    // The poster is still tapped while the page stays
    // visible, so the player can mount and a later
    // pass isolates the real stage.
    expect(js, contains('clickPoster(docPoster)'));
  });

  test('§921 only a visible dialog survives isolation', () {
    final String js = episodePlayerIsolationJs(hanime)!;
    expect(js, contains('visibleDialogIn'));
    expect(js, contains('var isDialog = visibleDialogIn(el)'));
    // §917 session-refresh dialog still exempt when
    // it actually shows.
    expect(js, contains('dialog[open]'));
  });

  test('§921 started needs a sourced ready video', () {
    final String js = episodePlayerIsolationJs(hanime)!;
    expect(js, contains('sourcedReady'));
    expect(js, contains('v.readyState >= 1'));
    expect(js, contains('!posterVisible(posterNow) && sourcedReady'));
  });

  test('§921 timed-out isolation restores the page', () {
    final String js = episodePlayerIsolationJs(hanime)!;
    expect(js, contains('function unisolate()'));
    expect(js, contains('__fluffyUnisolated'));
    expect(js, contains('if (!started && !anyPlaying(document)) unisolate()'));
    // Untouched styles are remembered before the box
    // and player are restyled.
    expect(js, contains('__fluffyBoxCss'));
    expect(js, contains('__fluffyPlayerCss'));
  });

  test('§921 probe aborts only on a visible session modal', () {
    expect(hanimeStreamProbeJs, contains('getComputedStyle(d)'));
    expect(hanimeStreamProbeJs, contains('error:session-modal'));
    expect(hanimeStreamProbeJs, contains("post('stream:'"));
    // Sisters keep their routes; Hanime still routes
    // integrated first, window only as fallback.
    expect(desktopIntegratedKind(hanime), DesktopIntegratedKind.hanime);
  });
}
