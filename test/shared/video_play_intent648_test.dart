import 'dart:async';

import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

import '../_support/harness.dart';
import '../_support/video.dart';

class _SlowOpenPlayer extends FakePlatformPlayer {
  final Completer<void> gate = Completer<void>();

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    await gate.future;
    return super.open(playable, play: play);
  }
}

void main() {
  setUpAll(() async => initializeTestApp());

  test('§648 play during open survives open(play: false)', () async {
    final _SlowOpenPlayer platform = _SlowOpenPlayer();
    final VideoPlayer player = VideoPlayer(platformPlayer: platform);
    final Future<void> loading = player.load('https://e621.net/x.mp4');
    // Queue next/back: play() lands while open is in flight.
    await player.play();
    expect(player.state.playing, isTrue);
    platform.gate.complete();
    await loading;
    expect(player.state.playing, isTrue);
  });

  test('§648 pause during open stays paused', () async {
    final _SlowOpenPlayer platform = _SlowOpenPlayer();
    final VideoPlayer player = VideoPlayer(platformPlayer: platform);
    final Future<void> loading = player.load('https://e621.net/y.mp4');
    await player.play();
    await player.pause();
    platform.gate.complete();
    await loading;
    expect(player.state.playing, isFalse);
  });
}
