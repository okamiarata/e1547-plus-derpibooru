import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/harness.dart';
import '../_support/video.dart';

/// §473: starting music while a video plays (or the
/// reverse) pauses the previous player — one sound at a
/// time, the player actually changes.
void main() {
  setUpAll(initializeTestApp);

  test('§473 play pauses every other loaded player', () async {
    final VideoService service = fakeVideoService();
    final VideoPlayer video = service.getVideo('https://x.test/v.mp4');
    final VideoPlayer music = service.getVideo('https://x.test/s.mp3');
    await Future<void>.delayed(Duration.zero);
    await video.play();
    expect(video.state.playing, isTrue);
    await music.play();
    expect(music.state.playing, isTrue);
    expect(video.state.playing, isFalse);
    await video.play();
    expect(video.state.playing, isTrue);
    expect(music.state.playing, isFalse);
  });
}
