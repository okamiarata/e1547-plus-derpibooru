import 'dart:io';

import 'package:e1547/shared/data/media_headers.dart';
import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §916 (Okami 2026-12-22 02:02 CST, §914 desktop:
/// «Bilibili ya no reproduce en escritorio», black
/// integrated stage 00:00/00:00 on BV1DhyAz9EYR):
/// playurl rotates the durl mp4 across mirror
/// families (bilivideo.com, bilivideo.cn,
/// upos-*.akamaized.net) by viewer IP — verified
/// live guest 2026-12-22, primary/backup swapped
/// families between calls, bilivideo answers 403 to
/// every header shape except desktop agent +
/// Referer (206), and the same mp4 decodes fine
/// (h264/aac) once served. §908 shaped only
/// bilivideo.com/hdslb and §895 kept only the
/// primary mirror, so an unshaped or refusing
/// primary was a black stage despite a working
/// backup in the same answer.
void main() {
  test('§916 every Bilibili mirror family carries the site shape', () {
    for (final String url in [
      'https://upos-sz-mirrorcosov.bilivideo.com/upgcxcode/x.mp4?e=y',
      'https://upos-hz-mirrorcosov.bilivideo.cn/upgcxcode/x.mp4?e=y',
      'https://mcdn.bilivideo.cn/upgcxcode/x.mp4?e=y',
      'https://upos-hz-mirrorakam.akamaized.net/upgcxcode/x.mp4?e=y',
      'https://i0.hdslb.com/bfs/archive/x.jpg',
    ]) {
      final Map<String, String>? headers = mediaHttpHeaders(url);
      expect(headers, isNotNull, reason: url);
      expect(headers!['Referer'], 'https://www.bilibili.com/', reason: url);
      expect(headers['User-Agent'], contains('X11; Linux x86_64'), reason: url);
      expect(headers['User-Agent'], isNot(contains('Mobile')), reason: url);
    }
    // A non-upos akamaized host is another service:
    // never claimed with Bilibili's Referer.
    expect(isBilibiliMediaHost('upos-hz-mirrorakam.akamaized.net'), isTrue);
    expect(isBilibiliMediaHost('example.akamaized.net'), isFalse);
    expect(isBilibiliMediaHost('akamaized.net'), isFalse);
    expect(
      mediaHttpHeaders('https://example.akamaized.net/x.mp4')?['Referer'],
      isNot('https://www.bilibili.com/'),
    );
  });

  test('§916 playurl candidates keep primary + backups deduped', () {
    final Object data = {
      'code': 0,
      'data': {
        'durl': [
          {
            'url': 'https://upos-sz-mirrorcosov.bilivideo.cn/x.mp4?e=y',
            'backup_url': [
              'https://upos-hz-mirrorakam.akamaized.net/x.mp4?e=y',
              'https://upos-sz-mirrorcosov.bilivideo.cn/x.mp4?e=y',
              '',
            ],
          },
        ],
      },
    };
    expect(bilibiliStreamsFromPlayData(data), [
      'https://upos-sz-mirrorcosov.bilivideo.cn/x.mp4?e=y',
      'https://upos-hz-mirrorakam.akamaized.net/x.mp4?e=y',
    ]);
    // §895 single-stream reader keeps its contract.
    expect(
      bilibiliStreamFromPlayData(data),
      'https://upos-sz-mirrorcosov.bilivideo.cn/x.mp4?e=y',
    );
    expect(bilibiliStreamsFromPlayData(null), isEmpty);
    expect(bilibiliStreamsFromPlayData({'data': {}}), isEmpty);
  });

  test('§916 integrated route probes mirrors, window on all-refused', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('_pickBilibiliStream('));
    expect(video, contains('bilibiliStreamsFromPlayData(play)'));
    expect(video, contains("'BilibiliIntegrated mirror probe'"));
    // Probe sends the exact headers mpv will send.
    expect(video, contains('mediaHttpHeaders(stream)'));
    expect(video, contains('bytes=0-0'));
    // Inconclusive probe keeps the primary; explicit
    // refusal on every mirror returns null so the
    // §852 window plays it instead of a black stage.
    expect(video, contains('return refused ? null : candidates.firstOrNull;'));
  });
}
