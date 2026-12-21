import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §843 (Okami 2026-12-21 09:07 CST): many Bilibili
/// videos answered the generic playback error in the
/// app while the watch page played externally;
/// example BV1DqH764EoA. §791's embed lacked the
/// official share form's isOutside/aid/cid and used
/// page= where the share form carries p=.
void main() {
  test('§843 example video gets the official outside form', () {
    final String url = embeddedPlayerUrlFor(
      'https://www.bilibili.com/video/BV1DqH764EoA/',
    );
    expect(url, startsWith('https://player.bilibili.com/player.html?'));
    expect(url, contains('isOutside=true'));
    expect(url, contains('bvid=BV1DqH764EoA'));
    expect(url, contains('p=1'));
    expect(url, isNot(contains('page=')));
    expect(bilibiliEmbedNeedsIds(url), isTrue);
    expect(
      bilibiliViewApiUrl(url),
      'https://api.bilibili.com/x/web-interface/view?bvid=BV1DqH764EoA',
    );
    // Streaming resolution is the same shared form.
    expect(
      streamingResolvedUrl('https://www.bilibili.com/video/BV1DqH764EoA/'),
      url,
    );
  });

  test('§843 view answer fills aid/cid, part cid wins', () {
    final String? embed = bilibiliEmbedFromViewData(
      'https://www.bilibili.com/video/BV1DqH764EoA/?p=2',
      {
        'code': 0,
        'data': {
          'aid': 123456,
          'bvid': 'BV1DqH764EoA',
          'cid': 111,
          'pages': [
            {'page': 1, 'cid': 111},
            {'page': 2, 'cid': 222},
          ],
        },
      },
    );
    expect(embed, contains('isOutside=true'));
    expect(embed, contains('aid=123456'));
    expect(embed, contains('bvid=BV1DqH764EoA'));
    expect(embed, contains('cid=222'));
    expect(embed, contains('p=2'));
    expect(bilibiliEmbedNeedsIds(embed!), isFalse);
    // A refused/empty view answer falls back, never hangs.
    expect(
      bilibiliEmbedFromViewData(
        'https://www.bilibili.com/video/BV1DqH764EoA/',
        {'code': -404, 'data': null},
      ),
      isNull,
    );
  });

  test('§843 saved §791 player and card aid/cid normalize', () {
    final String saved = embeddedPlayerUrlFor(
      'https://player.bilibili.com/player.html'
      '?bvid=BV1DqH764EoA&page=1&high_quality=1&danmaku=0&autoplay=1',
    );
    expect(saved, contains('isOutside=true'));
    expect(saved, contains('p=1'));
    expect(saved, isNot(contains('page=')));
    // API rows naming aid/cid carry them into the card,
    // so the embed is complete without a round trip.
    final List<StreamingEntry> entries = bilibiliEntriesFromApi({
      'data': {
        'item': [
          {
            'aid': 123456,
            'cid': 789,
            'bvid': 'BV1DqH764EoA',
            'title': 'ejemplo',
            'pic': '//i0.hdslb.com/a.jpg',
            'owner': {'name': 'autor'},
          },
        ],
      },
    });
    expect(entries.single.url, contains('aid=123456'));
    expect(entries.single.url, contains('cid=789'));
    final String embed = streamingResolvedUrl(entries.single.url);
    expect(embed, contains('aid=123456'));
    expect(embed, contains('cid=789'));
    expect(bilibiliEmbedNeedsIds(embed), isFalse);
    // External open still goes to the watch page, part kept.
    expect(
      canonicalExternalVideoUrl(embed),
      'https://www.bilibili.com/video/BV1DqH764EoA',
    );
    expect(
      canonicalExternalVideoUrl(
        'https://player.bilibili.com/player.html'
        '?isOutside=true&aid=1&bvid=BV1DqH764EoA&cid=2&p=3',
      ),
      'https://www.bilibili.com/video/BV1DqH764EoA?p=3',
    );
  });

  test('§843 player resolves ids before loading, bounded', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('bilibiliEmbedNeedsIds(url)'));
    expect(video, contains('bilibiliViewApiUrl(url)'));
    expect(video, contains('bilibiliEmbedFromViewData('));
    expect(video, contains('Duration(seconds: 8)'));
    // One shared builder: no other surface hand-builds
    // the Bilibili player URL.
    final String streaming = File(
      'lib/studio/data/streaming_sources.dart',
    ).readAsStringSync();
    expect(streaming, contains('bilibiliOfficialEmbedUrl(raw.trim())'));
    expect(streaming, isNot(contains('player.bilibili.com/player.html')));
  });
}
