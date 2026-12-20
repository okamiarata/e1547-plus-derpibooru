import 'dart:io';

import 'package:e1547/shared/widget/video.dart';
import 'package:flutter_test/flutter_test.dart';

/// §785 (Okami 2026-12-20 01:11 CST): a Nextcloud/WebDAV
/// mp4 still failed on build §763 with "Video did not
/// play", bar at 00:00/00:00. §754 extended only the
/// frame watchdog, which arms after video params arrive;
/// here the demuxer never opened, so no params/duration
/// ever existed and the 25s load watchdog (or an mpv
/// error) failed it with no alternate attempt.
void main() {
  const String dav =
      'https://admin:app%20pass@cloud.example.com'
      '/remote.php/dav/files/admin/Videos/movie%20one.mp4';

  test('§785 DAV file that never opened retries once', () {
    expect(
      videoShouldRetryWithUserInfo(
        media: dav,
        alreadyRetried: false,
        hasDuration: false,
        rendered: false,
      ),
      isTrue,
    );
    // Only once.
    expect(
      videoShouldRetryWithUserInfo(
        media: dav,
        alreadyRetried: true,
        hasDuration: false,
        rendered: false,
      ),
      isFalse,
    );
    // Never after it actually opened/rendered.
    expect(
      videoShouldRetryWithUserInfo(
        media: dav,
        alreadyRetried: false,
        hasDuration: true,
        rendered: false,
      ),
      isFalse,
    );
    expect(
      videoShouldRetryWithUserInfo(
        media: dav,
        alreadyRetried: false,
        hasDuration: false,
        rendered: true,
      ),
      isFalse,
    );
    // Plain web media and local files keep the old path.
    expect(
      videoShouldRetryWithUserInfo(
        media: 'https://cloud.example.com/movie.mp4',
        alreadyRetried: false,
        hasDuration: false,
        rendered: false,
      ),
      isFalse,
    );
    expect(
      videoShouldRetryWithUserInfo(
        media: '/storage/emulated/0/movie.mp4',
        alreadyRetried: false,
        hasDuration: false,
        rendered: false,
      ),
      isFalse,
    );
    expect(
      videoShouldRetryWithUserInfo(
        media: null,
        alreadyRetried: false,
        hasDuration: false,
        rendered: false,
      ),
      isFalse,
    );
  });

  test('§785 load watchdog waits while buffering, then retries', () {
    final String player = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    // Load watchdog (not only the §754 frame watchdog)
    // extends while mpv buffers a large DAV file.
    expect(player, contains('state.buffering && _loadWatchdogExtensions < 12'));
    // Both failure doors try the alternate transport
    // before marking failure.
    expect(player, contains('if (_retryWithUserInfo()) return;'));
    // Retry keeps userinfo for ffmpeg HTTP auth, drops
    // the duplicate Authorization header, and switches
    // to software decode.
    expect(player, contains('_useUserinfoTransport = true;'));
    expect(player, contains("key.toLowerCase() == 'authorization'"));
    expect(player, contains("await native.setProperty('cache', 'yes');"));
    expect(
      player,
      contains("await native.setProperty('demuxer-max-bytes', '64MiB');"),
    );
    // Credentials never reach logs: eviction key redacted
    // like load/unload already were (§754).
    expect(player, contains("'spare': mediaUrlWithoutUserInfo(spare)"));
    expect(player, isNot(contains("'spare': spare,")));
  });
}
