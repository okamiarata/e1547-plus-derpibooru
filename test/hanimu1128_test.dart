import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// §1128 Hanimu expanded player showed no background
/// blur (Okami 2026-12-28 10:41 CST PC, Streaming
/// Hanimu «Solo leveling The Animation / Maplestar»,
/// video centered on plain black sides: «En hanimu
/// el reproductor no muestra blur del fondo»).
/// §1097 read the site rule (nothing drawn over the
/// image) as no blur around Hanimu either and
/// excluded it from the fill stage's poster
/// background. The one general blur (§951) paints
/// behind/around the contained rectangle, never
/// over it; the embed gives no frame, so the
/// official poster/thumbnail fills blurred+darkened
/// like every other WebView fallback, and the
/// controls row below floats over that same blur
/// instead of its own black strip (§1101 title
/// above, §1102 inactivity hide/grow untouched).
void main() {
  test('§1128 Hanimu joins the fill poster blur', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    final int start = video.indexOf('final Widget? posterBackground =');
    expect(start, greaterThanOrEqualTo(0));
    final String gate = video.substring(start, start + 220);
    // No Hanimu exclusion anymore; integrated native
    // stages still blur the video itself instead.
    expect(gate, isNot(contains('!_isHanimu')));
    expect(gate, contains('!showIntegrated'));
    expect(gate, contains('widget.fillBackgroundUrl.isNotEmpty'));
    // Blurred + darkened official poster, cover fill.
    final String body = video.substring(start, start + 1600);
    expect(body, contains('ImageFilter.blur('));
    expect(body, contains('fit: BoxFit.cover'));
    expect(body, contains('Color(0x59000000)'));
    // Painted behind the contained stage, full area.
    expect(
      video,
      contains('Positioned.fill(child: posterBackground)'),
    );
  });

  test('§1128 controls row floats over the blur', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    final int row = video.indexOf('child: _hanimuControls(context)');
    expect(row, greaterThanOrEqualTo(0));
    final String before = video.substring(row - 900, row);
    // §1102 hide wiring intact, no black strip.
    expect(before, contains('AnimatedOpacity('));
    expect(before, contains('opacity: hidden > 0 ? 0 : 1'));
    expect(before, isNot(contains('color: Colors.black')));
    // Detail (non-fill) keeps its black controls row.
    expect(
      video,
      contains(
        'ColoredBox(color: Colors.black, child: _hanimuControls(context))',
      ),
    );
  });

  test('§1128 expanded page passes the poster', () {
    final String playlist = File(
      'lib/studio/widget/playlist.dart',
    ).readAsStringSync();
    expect(playlist, contains('fillBackgroundUrl: item.thumbnailUrl'));
    // §1101 title/exit in flow above the stage stays.
    expect(playlist, contains('_titleBar(item)'));
  });
}
