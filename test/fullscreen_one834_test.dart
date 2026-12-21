import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// §834 (Okami 2026-12-20 22:22–22:24 CST): «los videos
/// tienen 2 botones para poner pantalla completa, el de
/// la app y el de el reproductor y cada uno da un
/// resultado diferente» + «El horizontal de la app sale
/// cortado». Captures: app button banded portrait with
/// «Open externally» below and cropped landscape;
/// player button stuck the video to the top in portrait
/// and to the left in landscape. One fullscreen only:
/// the app's centered contained stage in both
/// orientations, player fullscreen locked out.
void main() {
  test('§834 official embed iframe grants no fullscreen', () {
    final String html = embeddedIframePlayerHtml(
      'https://www.youtube.com/embed/abc123',
    );
    expect(html, isNot(contains('allowfullscreen')));
    expect(html, isNot(contains('fullscreen')));
    // Playback permissions stay.
    expect(html, contains('allow="autoplay; encrypted-media;'));
  });

  test('§834 top-level player fullscreen is locked out', () {
    const String js = embeddedPlayerFullscreenLockJs;
    // Same-origin player controls hidden, native
    // controls button included.
    expect(js, contains('::-webkit-media-controls-fullscreen-button'));
    expect(js, contains('.vjs-fullscreen-control'));
    expect(js, contains('button[class*="fullscreen" i]'));
    // Fullscreen APIs neutralized.
    expect(js, contains('Element.prototype.requestFullscreen'));
    expect(js, contains('webkitEnterFullscreen'));
    expect(js, contains("'fullscreenEnabled'"));
    // Cross-origin player iframe loses its permission.
    expect(js, contains("removeAttribute('allowfullscreen')"));
    // A slipped-in HTML fullscreen is exited at once:
    // leaving it with phone back black-stuck the app.
    expect(js, contains('document.exitFullscreen'));
    // Wired into every embedded player surface.
    final String shared = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(shared, contains('embeddedPlayerFullscreenLockJs'));
  });

  test('§834 app fullscreen fills contained, both orientations', () {
    // Centered 16:9 stage: landscape wider than 16:9
    // splits bars evenly (never cropped, never stuck
    // left); portrait centers the band vertically
    // (never stuck top).
    expect(
      embeddedFullscreenBoxSize(const Size(2400, 1080)),
      const Size(1920, 1080),
    );
    expect(
      embeddedFullscreenBoxSize(const Size(1080, 2400)),
      const Size(1080, 607.5),
    );
    // Fullscreen page sends embeds to the fill surface,
    // not the detail band inside a square hero box.
    final String page = File(
      'lib/post/widget/fullscreen/page.dart',
    ).readAsStringSync();
    expect(page, contains('PostVideoWidget(post: post, fill: true)'));
    expect(page, contains('isEmbedPlayerUrl(post.file!)'));
    // Fill centers in portrait too, no tall iframe.
    final String shared = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(shared, isNot(contains('Portrait keeps filling')));
    // Media viewer sibling: shared player + the one app
    // fullscreen button, no raw WebView of its own.
    final String viewer = File(
      'lib/studio/widget/media_viewer.dart',
    ).readAsStringSync();
    expect(viewer, contains('EmbeddedPagePlayer(url: url, fill: true)'));
    expect(viewer, contains('Icons.fullscreen'));
    expect(viewer, isNot(contains('WebViewWidget(controller:')));
  });
}
