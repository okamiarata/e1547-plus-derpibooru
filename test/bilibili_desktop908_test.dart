import 'dart:io';

import 'package:e1547/shared/data/media_headers.dart';
import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §908 (Okami 2026-12-22 00:41 CST, §901 desktop:
/// «Bilibili ya no reproduce en escritorio», black
/// stage with play button, bar below): the integrated
/// route resolved the durl mp4 (§896 buvid legs 200),
/// but the bilivideo CDN answers that mp4 403 to the
/// generic mobile agent VideoPlayer.load adds and 206
/// to a desktop agent (verified live guest
/// 2026-12-22 on BV1GzhF6vE4F: bare 403,
/// Referer+mobile 403, Referer+desktop 206) — the
/// site player is a desktop browser.
void main() {
  test('§908 bilivideo media carries Referer + desktop agent', () {
    final Map<String, String>? headers = mediaHttpHeaders(
      'https://upos-sz-mirrorcosov.bilivideo.com/upgcxcode/x.mp4?e=y',
    );
    expect(headers, isNotNull);
    expect(headers!['Referer'], 'https://www.bilibili.com/');
    expect(headers['User-Agent'], contains('X11; Linux x86_64'));
    expect(headers['User-Agent'], isNot(contains('Mobile')));
    // Covers on hdslb keep the same shape.
    final Map<String, String>? cover = mediaHttpHeaders(
      'https://i0.hdslb.com/bfs/archive/x.jpg',
    );
    expect(cover?['Referer'], 'https://www.bilibili.com/');
    expect(cover?['User-Agent'], contains('X11; Linux x86_64'));
  });

  test('§908 integrated Bilibili route still resolves durl', () {
    expect(
      desktopIntegratedKind('https://www.bilibili.com/video/BV1GzhF6vE4F'),
      DesktopIntegratedKind.bilibili,
    );
    expect(
      bilibiliStreamFromPlayData({
        'code': 0,
        'data': {
          'durl': [
            {
              'url': 'https://upos-sz-mirrorcosov.bilivideo.com/x.mp4?e=y',
              'backup_url': <String>[],
            },
          ],
        },
      }),
      contains('bilivideo.com'),
    );
    // Host-specific agent wins over the generic mobile
    // one in the player load (§906 rule).
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains("!mediaHeaders.containsKey('User-Agent')"));
  });
}
