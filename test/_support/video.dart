import 'dart:async';

import 'package:e1547/shared/shared.dart';
import 'package:media_kit/media_kit.dart';

class FakePlatformPlayer extends PlatformPlayer {
  FakePlatformPlayer() : super(configuration: const PlayerConfiguration());

  /// §438: recorded so tests can prove live streams never
  /// loop and reconnect by reopening the same stream.
  PlaylistMode? playlistMode;
  int openCount = 0;

  /// §971: recorded so mute routing is provable.
  double volume = 100;

  void _setPlaying(bool playing) {
    state = state.copyWith(playing: playing);
    playingController.add(playing);
  }

  // We have no ref to a native player so we pretend it never arrives
  @override
  Future<int> get handle => Completer<int>().future;

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    openCount++;
    _setPlaying(play);
  }

  @override
  Future<void> stop() async => _setPlaying(false);

  @override
  Future<void> play() async => _setPlaying(true);

  @override
  Future<void> pause() async => _setPlaying(false);

  @override
  Future<void> seek(Duration duration) async {
    state = state.copyWith(position: duration);
    positionController.add(duration);
  }

  /// §620: drive the media-session timestamp state.
  void setDuration(Duration duration) {
    state = state.copyWith(duration: duration);
    durationController.add(duration);
  }

  void setPosition(Duration position) {
    state = state.copyWith(position: position);
    positionController.add(position);
  }

  @override
  Future<void> setRate(double rate) async {
    state = state.copyWith(rate: rate);
    rateController.add(rate);
  }

  @override
  Future<void> setPlaylistMode(PlaylistMode playlistMode) async {
    this.playlistMode = playlistMode;
  }

  @override
  Future<void> setVolume(double volume) async {
    this.volume = volume;
    state = state.copyWith(volume: volume);
  }
}

VideoService fakeVideoService() => VideoService(
  createPlayer: () => VideoPlayer(platformPlayer: FakePlatformPlayer()),
);
