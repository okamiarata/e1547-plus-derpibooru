import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §852 (Okami 2026-12-21 14:26-14:28 CST, desktop):
/// Bilibili detail painted a black placeholder («En
/// escritorio no carga el reproductor ni siquiera»),
/// the playback-bar close button read as an asterisk,
/// and «Open externally» sat behind the description.
void main() {
  test('§852 desktop launch URL is the resolved embed, top-level', () {
    // Bilibili example from the capture: official
    // outside player, resolved aid/cid preserved.
    const String resolved =
        'https://player.bilibili.com/player.html?isOutside=true'
        '&aid=1&bvid=BV1DjmmzXEaG&cid=2&p=1';
    expect(
      desktopEmbedPlayerLaunchUrl(
        'https://www.bilibili.com/video/BV1DjmmzXEaG/',
        resolved,
      ),
      resolved,
    );
    // Empty resolution falls back to the shared embed form.
    expect(
      desktopEmbedPlayerLaunchUrl(
        'https://www.bilibili.com/video/BV1DjmmzXEaG/',
        '',
      ),
      contains('player.bilibili.com/player.html?isOutside=true'),
    );
    // Episode pages launch as themselves.
    expect(
      desktopEmbedPlayerLaunchUrl(
        'https://hanime.tv/videos/hentai/example-1',
        'https://hanime.tv/videos/hentai/example-1',
      ),
      'https://hanime.tv/videos/hentai/example-1',
    );
    expect(
      desktopEmbedPlayerTitle('https://www.bilibili.com/video/BV1DjmmzXEaG/'),
      contains('bilibili.com'),
    );
  });

  test('§852 desktop player is a native window, never black placeholder', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('desktop_webview_window'));
    expect(video, contains('_acquireDesktopWindow'));
    expect(video, contains('WebviewWindow.create'));
    expect(video, contains('desktopEmbedPlayerLaunchUrl'));
    // One window per video, refcounted across surfaces.
    expect(video, contains('_desktopEmbedWindows'));
    expect(video, contains('entry.refs++'));
    expect(video, contains('entry.refs--'));
    // Closed by hand: Play offered, no auto-reopen loop.
    expect(video, contains('userClosed'));
    expect(video, contains('The video is playing in a separate window'));
    // The old silent black icon placeholder is gone.
    expect(video, isNot(contains('Icons.ondemand_video_outlined')));
    // Media viewer embed no longer falls back on desktop.
    final String viewer = File(
      'lib/studio/widget/media_viewer.dart',
    ).readAsStringSync();
    expect(
      viewer,
      isNot(contains('embed != null && !philomenaDesktopWebView')),
    );
  });

  test('§852 stage contains itself above the Open externally row', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('buttonRowHeight'));
    expect(video, contains('constraints.maxHeight - buttonRowHeight'));
  });

  test('§852 playback bar paints one close X, never a doubled glyph', () {
    final String playlist = File(
      'lib/studio/widget/playlist.dart',
    ).readAsStringSync();
    // Modal menu up: bar hides its own X, overlay X is
    // the only one painted (§731 tap behaviour kept).
    expect(playlist, contains('hideClose: modalMenus > 0'));
    expect(playlist, contains('bool hideClose = false'));
    expect(playlist, contains('if (hideClose)'));
    final int ignore = playlist.indexOf('IgnorePointer(');
    final int overlay = playlist.indexOf("tooltip: context.tr('Close bar')");
    expect(overlay, greaterThan(ignore));
  });
}
