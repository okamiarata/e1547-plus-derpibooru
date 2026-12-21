// §836 (Okami 2026-12-20 22:33-22:34 CST): AniPM
// episode black, then «The player did not start».
import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§836 settlar player host may navigate main-frame', () {
    expect(
      embeddedNavigationAllowed(
        pageUrl: 'https://anipm.pk/anime/horror-collector-203473?ep=x',
        requestUrl: 'https://embed.settlar.io/embed/v1',
        isMainFrame: true,
      ),
      isTrue,
    );
    expect(
      embeddedNavigationAllowed(
        pageUrl: 'https://anipm.pk/anime/horror-collector-203473?ep=x',
        requestUrl: 'https://stripchat.com/popup',
        isMainFrame: true,
      ),
      isFalse,
    );
  });

  test('§836 stall probe waits for a late-mounting player', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('Timer.periodic(const Duration(seconds: 3)'));
    expect(video, contains('probes >= 15'));
    expect(video, contains('if (_playerStalled)'));
    expect(
      video,
      isNot(contains('Timer(const Duration(seconds: 12), () async')),
    );
  });

  test('§836 AniPM episode page is an episode page', () {
    expect(
      isEpisodePageUrl('https://anipm.pk/anime/horror-collector-203473?ep=abc'),
      isTrue,
    );
    expect(
      episodePlayerIsolationJs(
        'https://anipm.pk/anime/horror-collector-203473?ep=abc',
      ),
      isNotNull,
    );
  });
}
