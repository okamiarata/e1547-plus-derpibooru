import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:e1547/logs/logs.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_sub/flutter_sub.dart';
import 'package:media_kit/media_kit.dart';
import 'package:rxdart/rxdart.dart';
import 'package:url_launcher/url_launcher.dart' as urls;
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

export 'package:media_kit_video/media_kit_video.dart';

/// §670: the detail error banner shows only on a real
/// failure — never while the same shared player is playing
/// with advancing position/duration or a rendered frame
/// (e621 #6936210: banner over a bar at 00:04/00:44).
bool videoFailedBannerVisible({
  required bool failed,
  required bool playing,
  required Duration position,
  required Duration duration,
  required bool rendered,
}) =>
    failed &&
    !rendered &&
    !(playing && duration > Duration.zero) &&
    position <= Duration.zero;

/// §785: a WebDAV/Nextcloud file URL carries its Basic
/// credential as URL userinfo. The first load strips it
/// and sends a real Authorization header (§701); when
/// that transport never opens the demuxer on device
/// (Okami 2026-12-20: Nextcloud mp4 at 00:00/00:00,
/// "Video did not play", §754's frame watchdog never
/// armed because no params/duration ever arrived), one
/// retry keeps the userinfo in the URL so ffmpeg's own
/// HTTP auth carries it, with software decode. Only
/// before anything initialized, only once, and the
/// credential still never reaches logs or errors.
bool videoShouldRetryWithUserInfo({
  required String? media,
  required bool alreadyRetried,
  required bool hasDuration,
  required bool rendered,
}) {
  if (media == null || alreadyRetried || hasDuration || rendered) {
    return false;
  }
  final Uri? uri = Uri.tryParse(media.trim());
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.userInfo.contains(':');
}

class VideoPlayer extends Player {
  VideoPlayer({
    super.platformPlayer,
    this.loadTimeout = const Duration(seconds: 25),
    this.liveReconnectDelay = const Duration(seconds: 1),
  }) {
    _subscriptions.addAll([
      stream.videoParams.listen((event) {
        _hasParams = event.w != null && event.h != null;
        _update();
      }),
      stream.error.listen((event) {
        // §785: a DAV file whose header-auth load never
        // opened retries once with userinfo transport
        // instead of failing at 00:00/00:00.
        if (_retryWithUserInfo()) return;
        // §648: a transient mpv error while the shared
        // player is actually playing (bar 00:09/00:44)
        // must not stick as detail 'Video did not play'.
        if (!(state.playing && state.duration > Duration.zero)) {
          _setFailed(true);
        }
        _update();
        if (!_loadErrors.isClosed) _loadErrors.add(event);
      }),
      // Audio has no video params or first frame: a known
      // duration is its initialized signal.
      stream.duration.listen((event) {
        _hasDuration = event > Duration.zero;
        _update();
      }),
      stream.playing.listen((_) => _update()),
      stream.position.listen((_) => _update()),
      // §438: a live radio/streaming feed that ends (the
      // server drops the connection, mpv reaches the end
      // of its buffer) reconnects at the live edge instead
      // of looping the buffered fragment or stopping.
      stream.completed.listen((event) {
        if (event) _handleCompleted();
      }),
    ]);
  }

  // §406: the video controller (and its texture) is only
  // created when a video surface actually asks for it.
  // Creating it in the constructor for every audio player
  // touched WidgetsBinding/native video before any frame
  // existed — the grey/crash path Creator Music/Video
  // never took because it opens the Gallery detail route.
  VideoController? _controller;
  VideoController get controller {
    final VideoController existing = _controller ??= VideoController(this);
    if (!_frameWatchAttached) {
      _frameWatchAttached = true;
      unawaited(
        existing.waitUntilFirstFrameRendered
            .then((_) {
              _rendered = true;
              _everRendered = true;
              _update();
            })
            .catchError((_) {}),
      );
    }
    return existing;
  }

  bool _frameWatchAttached = false;

  final List<StreamSubscription> _subscriptions = [];

  final BehaviorSubject<bool> _initialized = BehaviorSubject.seeded(false);
  Stream<bool> get initialized => _initialized.stream;

  bool get isInitialized => _initialized.value;

  /// §404: a stream that never initializes (dead CDN,
  /// hotlink stall, login redirect) must fail honestly
  /// instead of spinning in loading forever.
  final Duration loadTimeout;

  /// §438: wait before reconnecting a dropped live stream.
  final Duration liveReconnectDelay;
  Timer? _loadWatchdog;
  final StreamController<String> _loadErrors =
      StreamController<String>.broadcast();
  Stream<String> get loadErrors => _loadErrors.stream;
  bool get failed => _failed;

  /// §436: live ICY song info of an internet-radio stream
  /// (mpv `metadata/by-key/icy-title`, fed by the stream's
  /// `StreamTitle='Artist - Song'` blocks — verified live
  /// on dj.bronyradio.com/streamhq.mp3). Null until the
  /// station sends one; reset on every load/unload so a
  /// previous station's song never lingers.
  final BehaviorSubject<String?> _streamTitle = BehaviorSubject.seeded(null);
  Stream<String?> get streamTitle => _streamTitle.stream;
  String? get currentStreamTitle => _streamTitle.value;
  bool _icyObserved = false;

  void _setStreamTitle(String? value) {
    final String? clean = value?.trim();
    final String? next = (clean == null || clean.isEmpty) ? null : clean;
    if (_streamTitle.isClosed || _streamTitle.value == next) return;
    _streamTitle.add(next);
  }

  /// Test seam / non-native fallback: feed a StreamTitle
  /// the way the mpv observer does.
  void debugSetStreamTitle(String? value) => _setStreamTitle(value);

  Future<void> _observeIcyTitle() async {
    if (_icyObserved) return;
    if (platform case NativePlayer native) {
      _icyObserved = true;
      try {
        await native.observeProperty('metadata/by-key/icy-title', (
          value,
        ) async {
          _setStreamTitle(value);
        });
      } on Object {
        _icyObserved = false;
      }
    }
  }

  /// §438: live radio/streaming playback. The shared
  /// player loops gallery videos (`PlaylistMode.single`),
  /// and a live stream reports a short buffered duration
  /// (Bronies Radio 0:34, PonyvilleFM 0:17 on the phone),
  /// so the station replayed that fragment in a loop
  /// instead of playing live continuously. A live player
  /// never loops and never seeks: when the stream ends
  /// while the user still wants it playing, it reconnects
  /// at the live edge.
  bool _live = false;
  bool get isLive => _live;
  bool _wantPlaying = false;
  Timer? _reconnectTimer;
  int _rapidReconnects = 0;
  DateTime? _lastReconnectAt;

  /// Marks this player as a live stream (radio/streaming)
  /// without reloading: no loop, no seekable fragment.
  void markLive() {
    if (_live) return;
    _live = true;
    unawaited(setPlaylistMode(PlaylistMode.none));
    if (platform case NativePlayer native) {
      unawaited(native.setProperty('loop-file', 'no'));
      unawaited(native.setProperty('force-seekable', 'no'));
    }
  }

  /// §907: subtitle sync offset on the native stage
  /// (mpv sub-delay: positive shows subtitles later,
  /// negative earlier — the same sign the WebView cue
  /// shift uses).
  Future<void> setSubtitleDelay(double seconds) async {
    if (platform case NativePlayer native) {
      await native.setProperty('sub-delay', '$seconds');
    }
  }

  void _handleCompleted() {
    if (!_live || !_wantPlaying || _media == null) return;
    if (_reconnectTimer?.isActive ?? false) return;
    final String media = _media!;
    final DateTime now = DateTime.now();
    if (_lastReconnectAt == null ||
        now.difference(_lastReconnectAt!) > const Duration(seconds: 60)) {
      _rapidReconnects = 0;
    }
    _rapidReconnects++;
    _lastReconnectAt = now;
    if (_rapidReconnects > 6) {
      // The station keeps dropping instantly: fail
      // honestly in the bar instead of reconnect-spamming.
      _wantPlaying = false;
      _setFailed(true);
      _update();
      if (!_loadErrors.isClosed) {
        _loadErrors.add(
          'Live stream keeps disconnecting: '
          '${mediaUrlWithoutUserInfo(media)}',
        );
      }
      return;
    }
    _reconnectTimer = Timer(liveReconnectDelay, () async {
      if (!_live || !_wantPlaying || _media != media) return;
      await load(media, live: true);
      if (!_wantPlaying || _media != media) return;
      await play();
    });
  }

  /// Test seam: the stream ended the way mpv reports it.
  void debugSimulateCompleted() => _handleCompleted();

  @override
  Future<void> play() {
    _wantPlaying = true;
    _reconnectTimer?.cancel();
    // §473: one player at a time. Starting music while a
    // video played (or a video while music played) left
    // the old player running underneath — the bar/detail
    // changed but the sound did not. Pause every other
    // loaded player.
    for (final VideoPlayer other in VideoService._videos.values) {
      if (other != this && other.state.playing) {
        unawaited(other.pause());
      }
    }
    return super.play();
  }

  @override
  Future<void> pause() {
    _wantPlaying = false;
    _reconnectTimer?.cancel();
    return super.pause();
  }

  @override
  Future<void> stop() {
    _wantPlaying = false;
    _reconnectTimer?.cancel();
    return super.stop();
  }

  bool _rendered = false;
  bool get rendered => _rendered;

  // §1043: waitUntilFirstFrameRendered completes
  // once per controller, so its signal is only live
  // until the first frame ever paints. While live
  // and a surface is attached, «playing with
  // advancing position but no frame» is a black
  // stage (Hanime Android after the ad), not the
  // §648 unmounted-surface case; once spent, that
  // exemption returns and nothing is yanked.
  bool _everRendered = false;
  bool get frameSignalLive => _frameWatchAttached && !_everRendered;

  // §1043: the headers the current media loaded
  // with (Hanime Referer/Origin/agent §1003) —
  // watchdog retries reload the same media and
  // must ride the same shape, never bare mpv.
  Map<String, String> _extraHeaders = const {};
  bool _hasParams = false;
  bool _softwareDecodeRetry = false;
  int _watchdogExtensions = 0;
  // §785: DAV auth-transport retry state (see
  // videoShouldRetryWithUserInfo).
  bool _userinfoRetryUsed = false;
  bool _useUserinfoTransport = false;
  int _loadWatchdogExtensions = 0;
  Timer? _frameWatchdog;
  bool _hasDuration = false;
  bool _failed = false;

  String? _media;
  String? get media => _media;

  int _leases = 0;

  bool get isLeased => _leases > 0;

  /// §670: flipping failure must notify listeners even when
  /// [initialized] stays true (failed → playing): the detail
  /// only rebuilt on initialized, so its error banner stuck
  /// over the playing shared player. Re-emit the current
  /// initialized value so every surface re-reads [failed].
  void _setFailed(bool value) {
    if (_failed == value) return;
    _failed = value;
    if (!_initialized.isClosed) _initialized.add(_initialized.value);
  }

  void _update() {
    if (_initialized.isClosed) return;
    // §631: a video with duration/params but no rendered
    // frame is NOT initialized — on Linux it painted
    // black with progress running and no sound. Audio
    // (no params) still initializes on duration.
    // §648: playing with a real duration/position is
    // proof of playback — clear any sticky failure and
    // let the detail mount the shared surface.
    if (_rendered ||
        (state.playing && _hasDuration && state.position > Duration.zero)) {
      _setFailed(false);
    }
    bool value =
        _failed ||
        (_rendered && _hasParams) ||
        (_hasDuration && !_hasParams) ||
        (state.playing && _hasDuration);
    if (value) _loadWatchdog?.cancel();
    if (_hasParams && !_rendered && !_failed) _armFrameWatchdog();
    if (_initialized.value == value) return;
    _initialized.add(value);
  }

  /// §785: one alternate-transport retry for a DAV
  /// file that never opened. Returns true when the
  /// retry started (caller must not mark failure).
  bool _retryWithUserInfo() {
    if (!videoShouldRetryWithUserInfo(
      media: _media,
      alreadyRetried: _userinfoRetryUsed,
      hasDuration: _hasDuration,
      rendered: _rendered,
    )) {
      return false;
    }
    _userinfoRetryUsed = true;
    _useUserinfoTransport = true;
    // The same retry also switches decode: a codec the
    // hardware path refuses looks identical at 00:00.
    _softwareDecodeRetry = true;
    final String media = _media!;
    final bool playing = _wantPlaying;
    unawaited(() async {
      await load(media, live: _live, extraHeaders: _extraHeaders);
      if (_media == media && playing && !state.playing) {
        await play();
      }
    }());
    return true;
  }

  /// §631: Linux black-video watchdog. Progress ran
  /// (demuxer fine) but no frame/sound: retry once with
  /// software decode + PulseAudio/ALSA, then fail
  /// honestly instead of a silent black surface.
  void _armFrameWatchdog() {
    if (_frameWatchdog?.isActive ?? false) return;
    _frameWatchdog = Timer(const Duration(seconds: 6), () async {
      if (_rendered || _failed || _media == null) return;
      // §648: next/back or leaving search can leave this
      // surface unmounted while the bar keeps playing;
      // advancing playback is not a failure.
      // §1043: but with a surface attached and the
      // first-frame signal live, advancing audio with
      // no frame is the black stage itself (Hanime
      // Android after the ad) — fall through to the
      // software-decode retry instead of clearing.
      if (!frameSignalLive && state.playing && state.position > Duration.zero) {
        _setFailed(false);
        _update();
        return;
      }
      // §754: a Nextcloud/WebDAV mp4 can spend well over
      // 6s buffering its first frames over DAV range
      // requests (Okami 2026-12-19: demuxer open, params
      // known, watchdog failed it as "no frame or
      // sound"). While mpv is actively buffering, wait
      // instead of failing/reloading from zero.
      if (state.buffering && _watchdogExtensions < 5) {
        _watchdogExtensions++;
        _frameWatchdog = null;
        _armFrameWatchdog();
        return;
      }
      if (!_softwareDecodeRetry) {
        _softwareDecodeRetry = true;
        final String media = _media!;
        final Duration position = state.position;
        final bool playing = state.playing;
        // §1043: same headers as the first load —
        // a bare retry loses Hanime's Referer/Origin
        // shape and the manifest/key legs refuse.
        await load(media, live: _live, extraHeaders: _extraHeaders);
        if (_media != media) return;
        if (position > Duration.zero) await seek(position);
        if (playing) await play();
        _armFrameWatchdog();
        return;
      }
      _setFailed(true);
      _update();
      if (!_loadErrors.isClosed) {
        _loadErrors.add(
          'Video did not render on this device (no frame or sound). '
          'Check libmpv/ffmpeg and audio output, then retry.',
        );
      }
    });
  }

  Future<void> load(
    String media, {
    bool live = false,
    Map<String, String> extraHeaders = const {},
  }) async {
    if (_media != media) {
      _userinfoRetryUsed = false;
      _useUserinfoTransport = false;
      _softwareDecodeRetry = false;
    }
    _media = media;
    _extraHeaders = extraHeaders;
    if (live) markLive();
    _setStreamTitle(null);
    _setFailed(false);
    _watchdogExtensions = 0;
    _rendered = false;
    _hasParams = false;
    _hasDuration = false;
    if (!_softwareDecodeRetry) _frameWatchdog?.cancel();
    _update();
    _loadWatchdog?.cancel();
    // §404: only web media can stall on the network; a
    // local file either opens or errors right away.
    final Uri? uri = Uri.tryParse(media);
    final bool web =
        uri != null && (uri.scheme == 'http' || uri.scheme == 'https');
    if (web) {
      _loadWatchdogExtensions = 0;
      void armLoadWatchdog() {
        _loadWatchdog = Timer(loadTimeout, () {
          if (_media != media || _initialized.value) return;
          // §785: §754 extended only the frame watchdog,
          // which arms after params arrive; a large DAV
          // mp4 (moov at the end, range buffering) can
          // spend the whole load timeout before any
          // params/duration exist. While mpv is actively
          // buffering, wait instead of failing at 00:00.
          if (state.buffering && _loadWatchdogExtensions < 12) {
            _loadWatchdogExtensions++;
            armLoadWatchdog();
            return;
          }
          if (_retryWithUserInfo()) return;
          _setFailed(true);
          _update();
          if (!_loadErrors.isClosed) {
            _loadErrors.add(
              'Timed out loading ${mediaUrlWithoutUserInfo(media)}',
            );
          }
        });
      }

      armLoadWatchdog();
    }
    try {
      if (platform case NativePlayer native) {
        await native.setProperty('stream-buffer-size', '32MiB');
        // §754: the software-decode retry must actually
        // switch decode on Android too — before, only
        // Linux got hwdec=no and the retry reloaded the
        // same failing hardware path.
        if (_softwareDecodeRetry) {
          await native.setProperty('hwdec', 'no');
        }
        if (Platform.isLinux) {
          // §631: blep video on Linux was black with no
          // sound while progress ran — hardware decode /
          // audio-output selection. Software decode and
          // explicit PulseAudio/ALSA, unmuted.
          await native.setProperty('hwdec', 'no');
          await native.setProperty('ao', 'pulse,alsa');
          await native.setProperty('mute', 'no');
          await native.setProperty('volume', '100');
        }
        if (web && !_live) {
          // §785: a finite web file (DAV mp4) needs the
          // demuxer cache on so range buffering and a
          // moov-at-the-end index can arrive without
          // restarting the stream from zero.
          await native.setProperty('cache', 'yes');
          await native.setProperty('demuxer-max-bytes', '64MiB');
          await native.setProperty('demuxer-max-back-bytes', '32MiB');
        }
        if (_live) {
          // §438: continuous live playback — never loop
          // the buffered fragment, never treat the stream
          // as a seekable file with an end.
          await native.setProperty('loop-file', 'no');
          await native.setProperty('force-seekable', 'no');
          await native.setProperty('cache', 'yes');
          await native.setProperty('cache-pause', 'yes');
        }
      }
      if (_live) await setPlaylistMode(PlaylistMode.none);
      // §436: observe before open so the first ICY block
      // (sent right at connect) is not missed.
      await _observeIcyTitle();
      // §404: play with the same URL resolution and headers
      // images get (Inkbunny sid, SoFurry/Pixiv/FA Referer,
      // session/API-key headers) plus a browser User-Agent:
      // bare libmpv requests are the ones CDNs stall or 403.
      // §785: on the retry, the userinfo stays in the
      // requested URL (ffmpeg HTTP auth) and no duplicate
      // Authorization header rides along.
      final String resolved = _useUserinfoTransport
          ? media.trim()
          : resolveMediaUrl(media);
      final Map<String, String> mediaHeaders =
          mediaHttpHeaders(media) ?? const {};
      final Map<String, String> headers = {
        // §963: kind-shaped integrated headers win
        // over host-shaped ones (Anikoto CDN).
        ...extraHeaders,
        // §701: headers come from the ORIGINAL url —
        // resolveMediaUrl strips WebDAV userinfo, and
        // mediaHttpHeaders turns it into the Basic
        // Authorization header mpv actually sends.
        ...mediaHeaders,
        // §906: a host-specific agent from
        // mediaHttpHeaders (settlar desktop shape) wins
        // over the generic mobile one below.
        if (web && !mediaHeaders.containsKey('User-Agent'))
          'User-Agent':
              'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
              '(KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36',
      };
      headers.addAll(extraHeaders);
      if (_useUserinfoTransport) {
        headers.removeWhere((key, _) => key.toLowerCase() == 'authorization');
      }
      await open(
        Media(resolved, httpHeaders: headers.isEmpty ? null : headers),
        play: false,
      );
      // §648: next/back (or a tap) can call play() while
      // this open is still in flight; open(play: false)
      // then landed afterwards and left the new video
      // paused at 0:00 under a black hexagon (e621
      // #6929557). Honour the play intent after opening.
      if (_media == media && _wantPlaying && !state.playing) {
        await play();
      }
    } on Object catch (error) {
      if (_media != media) return;
      _setFailed(true);
      _update();
      if (!_loadErrors.isClosed) _loadErrors.add('$error');
    }
  }

  Future<void> unload() async {
    _loadWatchdog?.cancel();
    _frameWatchdog?.cancel();
    _softwareDecodeRetry = false;
    _watchdogExtensions = 0;
    _userinfoRetryUsed = false;
    _useUserinfoTransport = false;
    _loadWatchdogExtensions = 0;
    _reconnectTimer?.cancel();
    _wantPlaying = false;
    _live = false;
    _media = null;
    _setStreamTitle(null);
    _setFailed(false);
    _hasParams = false;
    _hasDuration = false;
    _update();
    await stop();
  }

  @override
  Future<void> dispose() async {
    _loadWatchdog?.cancel();
    _frameWatchdog?.cancel();
    _reconnectTimer?.cancel();
    await _loadErrors.close();
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _initialized.close();
    await _streamTitle.close();
    await super.dispose();
  }
}

class VideoService extends ChangeNotifier {
  VideoService({bool muteVideos = false, VideoPlayer Function()? createPlayer})
    : _muteVideos = muteVideos,
      _createPlayer = createPlayer ?? VideoPlayer.new;

  static void ensureInitialized() => MediaKit.ensureInitialized();

  // To prevent the app from crashing due tue OutOfMemoryErrors,
  // the list of all loaded videos is global.
  static final Map<String, VideoPlayer> _videos = {};

  // Disposing a Player closes the mpv wakeup callback,
  // which mpv can still invoke afterwards, aborting the process.
  static final List<VideoPlayer> _idle = [];

  final Logger _logger = Logger('Videos');

  final int maxLoaded = 3;

  final VideoPlayer Function() _createPlayer;

  bool _muteVideos;

  bool get muteVideos => _muteVideos;

  set muteVideos(bool value) {
    _muteVideos = value;
    _videos.values.forEach((e) => e.setVolume(muteVideos ? 0 : 100));
    // §971 (Okami 2026-12-24 13:48 CST Anikoto PC:
    // «el boton de mute no funciona, sigue sonando
    // aunque ponga mute»): the integrated native
    // player lives in its own registry, never in
    // this pool, so the detail/expanded VideoBar
    // mute (this global toggle) never reached it.
    // Drive every integrated player too, keeping
    // the bar's embed mute as its own flag so
    // unmuting one surface never unmutes the other.
    for (final _DesktopIntegratedPlayer entry
        in _desktopIntegratedPlayers.values) {
      entry.mutedByGlobal = value;
      entry.applyVolume();
    }
    notifyListeners();
    _logger.debug('Videos muted: {muted}', {'muted': _muteVideos});
  }

  VideoPlayer getVideo(String key, {bool live = false}) {
    // Re-inserting moves the key to the back of the map,
    // so that eviction walks from least to most recently used.
    VideoPlayer? player = _videos.remove(key);
    if (player != null) {
      // §438: a stream first opened as a file still stops
      // looping its fragment once a radio surface asks.
      if (live) player.markLive();
      return _videos[key] = player;
    }
    while (_videos.length >= maxLoaded) {
      String? spare;
      for (final MapEntry(:key, :value) in _videos.entries) {
        if (value.isLeased) continue;
        spare = key;
        break;
      }
      if (spare == null) {
        _logger.debug('Loading {loaded} videos, all others in use', {
          'loaded': _videos.length + 1,
        });
        break;
      }
      _logger.debug('Evicting {spare}, {loaded} of {max} videos loaded', {
        // §785: a DAV key carries its credential as
        // userinfo; never log it raw.
        'spare': mediaUrlWithoutUserInfo(spare),
        'loaded': _videos.length,
        'max': maxLoaded,
      });
      unloadVideo(spare);
    }
    player = _idle.isNotEmpty ? _idle.removeAt(0) : _createPlayer();
    _videos[key] = player;
    // §438: gallery videos loop; live radio/streaming
    // never does (it replayed the buffered fragment).
    player.setPlaylistMode(live ? PlaylistMode.none : PlaylistMode.single);
    player.setVolume(_muteVideos ? 0 : 100);
    // §404 headers/resolution live in load(); a failed open
    // surfaces through loadErrors, never an unhandled future.
    unawaited(player.load(key, live: live));
    _logger.debug('Loaded {video}', {'video': mediaUrlWithoutUserInfo(key)});
    return player;
  }

  /// §505: the key a player was loaded with, so the
  /// playback bar can adopt a Gallery song already playing
  /// in its detail instead of loading a second player.
  String? keyOf(VideoPlayer player) {
    for (final MapEntry<String, VideoPlayer> entry in _videos.entries) {
      if (identical(entry.value, player)) return entry.key;
    }
    return null;
  }

  /// §506: the already-loaded player for [key], if any,
  /// without loading a new one. The playback bar uses it
  /// to lease the very player a detail is sounding.
  static VideoPlayer? playerForKey(String key) => _videos[key];

  /// §506: lease bookkeeping is static because the player
  /// pool is: the playback bar (no VideoService of its
  /// own in scope at start time) must hold its player out
  /// of recycling while it sounds in the background.
  static void acquirePlayer(VideoPlayer player) => player._leases++;

  static void releasePlayer(VideoPlayer player) {
    if (player._leases == 0) return;
    player._leases--;
  }

  /// Keeps the player out of recycling until a matching [release].
  void acquire(VideoPlayer player) => acquirePlayer(player);

  void release(VideoPlayer player) => releasePlayer(player);

  void unloadVideo(String key) {
    VideoPlayer? player = _videos.remove(key);
    if (player == null) return;
    _idle.add(player);
    player.unload();
    _logger.debug('Unloaded {video}', {'video': mediaUrlWithoutUserInfo(key)});
  }
}

class VideoServiceProvider
    extends SubChangeNotifierProvider<Settings, VideoService> {
  VideoServiceProvider({super.child, TransitionBuilder? builder})
    : super(
        create: (context, settings) =>
            VideoService(muteVideos: settings.muteVideos.value),
        builder: (context, child) => Consumer2<VideoService, Settings>(
          builder: (context, service, settings, child) => SubListener(
            listenable: settings.muteVideos,
            listener: () => service.muteVideos = settings.muteVideos.value,
            builder: (context) => builder?.call(context, child) ?? child!,
          ),
          child: child,
        ),
      );
}

class VideoServiceVolumeControl extends StatelessWidget {
  const VideoServiceVolumeControl({super.key});

  @override
  Widget build(BuildContext context) {
    VideoService service = context.watch<VideoService>();
    bool muted = service.muteVideos;
    // §1443: bare InkWell — detail/media overlays and
    // the shell bar can sit outside any Material, and
    // the splash crashed Material.of on tap.
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: () => service.muteVideos = !muted,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Icon(
            muted ? Icons.volume_off : Icons.volume_up,
            size: 24,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

/// §913: the one playback timeline (volume, position,
/// seek slider with buffer, duration or LIVE) shared by
/// the audio player, the playlist bar and — since
/// §913 — the desktop integrated embed stage, which
/// painted the native stream with `controls: null` and
/// tap-to-pause only: no línea de reproducción at all
/// (Okami 2026-12-22 00:56 CST, Picarto integrated).
/// It lived in post/widget/shared, unreachable from
/// the shared embed player without an import cycle;
/// the frame fade it used to do itself is the caller's
/// concern now (both old callers already opted out).
class VideoBar extends StatefulWidget {
  const VideoBar({
    super.key,
    required this.player,
    this.showFullscreen = true,
    this.showValueIndicator = true,
    this.showPlayPause = false,
    this.foregroundColor,
    this.safeArea = true,
    this.onSeekStart,
    this.onSeekEnd,
  });

  final VideoPlayer player;
  final bool showFullscreen;

  /// §426: false where the bar has no Overlay ancestor
  /// (the app-shell playback bar): the Slider value
  /// indicator needs an Overlay and error-boxed there.
  final bool showValueIndicator;

  /// §913: play/pause inside the bar, for stages with
  /// no other transport (desktop integrated embed).
  /// The audio/playlist bars keep their own buttons.
  final bool showPlayPause;

  /// §913: times/icons on a black stage (integrated
  /// embed) instead of the surface foreground.
  final Color? foregroundColor;

  /// §913: false inside a stage box that is not at
  /// the screen edge (detail embed band).
  final bool safeArea;

  /// §913: seek drag hooks (fullscreen frame reveal).
  final VoidCallback? onSeekStart;
  final VoidCallback? onSeekEnd;

  @override
  State<VideoBar> createState() => _VideoBarState();
}

/// §1056 (Okami 2026-12-25 22:22 CST, Hanime Android:
/// «Si muevo la barra de reproduccion debajo del video
/// no se sincroniza con la de abajo» — detail bar at
/// 10:13, playback bar still at 00:44): every VideoBar
/// over one player shares ONE position. The position
/// stream alone left a bar stale after a seek on the
/// other surface (paused seek / a drag whose
/// onChangeEnd never landed kept `seeking` latched),
/// so a bar re-reads the player's real position
/// whenever it is not actively dragging, and a drag
/// older than [staleSeek] no longer blocks sync.
Duration videoBarSyncedPosition({
  required Duration local,
  required Duration player,
  required bool seeking,
  required Duration seekAge,
  Duration staleSeek = const Duration(seconds: 3),
}) {
  if (seeking && seekAge < staleSeek) return local;
  return player;
}

class _VideoBarState extends State<VideoBar> {
  bool playing = false;
  bool seeking = false;
  DateTime? _seekStartedAt;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  Duration buffer = Duration.zero;
  Timer? _syncTimer;

  List<StreamSubscription> subscriptions = [];

  @override
  void initState() {
    super.initState();
    _subscribe();
    // §1056: shared-position heartbeat — a seek made
    // on any other surface (detail bar, playback bar,
    // fullscreen) lands here within half a second
    // even when no position event follows it.
    _syncTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted) return;
      // §1067 (Okami 2026-12-26 00:31 CST, Hanime
      // Android detail 02:28 vs playback bar 02:11:
      // «Sigue bugeada la barra de reproduccion»):
      // repaint unconditionally and let build read
      // the player's real position — a bar whose
      // position stream went quiet (background bar
      // under the detail) can never sit 17 s behind
      // the sounding player again.
      setState(() {
        position = videoBarSyncedPosition(
          local: position,
          player: widget.player.state.position,
          seeking: seeking,
          seekAge: _seekStartedAt == null
              ? Duration.zero
              : DateTime.now().difference(_seekStartedAt!),
        );
        if (seeking &&
            _seekStartedAt != null &&
            DateTime.now().difference(_seekStartedAt!) >=
                const Duration(seconds: 3)) {
          seeking = false;
          _seekStartedAt = null;
        }
        playing = widget.player.state.playing;
        if (widget.player.state.duration > Duration.zero) {
          duration = widget.player.state.duration;
        }
      });
    });
  }

  @override
  void didUpdateWidget(covariant VideoBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player == widget.player) return;
    // §1221: a different player instance (enroll handing
    // playback back to the detail surface) starts from
    // ITS clock — never the released instance's stale
    // position/playing/seeking latch (bar at 00:03 while
    // the video played on, Anikoto 2026-12-30 14:09 CST).
    seeking = false;
    _seekStartedAt = null;
    for (final s in subscriptions) {
      s.cancel();
    }
    subscriptions.clear();
    _subscribe();
  }

  void _subscribe() {
    playing = widget.player.state.playing;
    position = widget.player.state.position;
    duration = widget.player.state.duration;
    buffer = widget.player.state.buffer;
    subscriptions.addAll([
      widget.player.stream.playing.listen((event) {
        if (!mounted) return;
        setState(() {
          playing = event;
          // §1056: play/pause on another surface also
          // re-syncs the shared position.
          if (!seeking) position = widget.player.state.position;
        });
      }),
      widget.player.stream.completed.listen((event) {
        if (!mounted) return;
        setState(() {
          position = Duration.zero;
        });
      }),
      widget.player.stream.position.listen((event) {
        if (!mounted) return;
        setState(() {
          if (!seeking) position = event;
        });
      }),
      widget.player.stream.duration.listen((event) {
        if (!mounted) return;
        setState(() {
          duration = event;
        });
      }),
      widget.player.stream.buffer.listen((event) {
        if (!mounted) return;
        setState(() {
          buffer = event;
        });
      }),
    ]);
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    for (final s in subscriptions) {
      s.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // §1067: never paint a stale local position —
    // outside an active drag the bar shows the
    // sounding player's real position, so detail
    // bar, playback bar and fullscreen agree.
    if (!seeking) position = widget.player.state.position;
    // The audio bar rides inside the ContentHero flight,
    // whose shuttle sits in the Navigator overlay outside
    // any Material: unstyled times inherited the fallback
    // text style there and flashed huge and red while
    // entering/leaving fullscreen (phone video
    // 2026-12-09). Fixed size/scale keeps the layout from
    // jumping through the transition and rotation.
    final TextStyle timeStyle = TextStyle(
      fontSize: 14,
      height: 1,
      color: widget.foregroundColor ?? Theme.of(context).colorScheme.onSurface,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    // §438: a live stream has no seekable duration — the
    // short buffered length mpv reports (0:17, 0:34) is
    // not the station's end. The bar shows elapsed time
    // and LIVE, with no seek into the fragment.
    final bool live = widget.player.isLive;
    final double timeWidth = live || duration.inHours > 0 ? 56 : 40;
    Widget time(Duration value) => SizedBox(
      width: timeWidth,
      child: Text(
        videoTime(value),
        style: timeStyle,
        textScaler: TextScaler.noScaling,
        textAlign: TextAlign.center,
        maxLines: 1,
        softWrap: false,
      ),
    );
    final Widget bar = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (widget.showPlayPause)
                IconButton(
                  icon: Icon(
                    playing ? Icons.pause : Icons.play_arrow,
                    color: widget.foregroundColor ?? Colors.white,
                  ),
                  tooltip: playing ? 'Pause' : 'Play',
                  onPressed: () =>
                      playing ? widget.player.pause() : widget.player.play(),
                ),
              const VideoServiceVolumeControl(),
              const SizedBox(width: 4),
              time(position),
              Flexible(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    showValueIndicator: widget.showValueIndicator
                        ? null
                        : ShowValueIndicator.never,
                  ),
                  child: Slider(
                    // §386: duration is zero until the stream
                    // loads; a zero max grey-screened the
                    // player bar over the whole app.
                    max: live || duration.inMilliseconds <= 0
                        ? 1.0
                        : duration.inMilliseconds.toDouble(),
                    value: live
                        ? 1.0
                        : position.inMilliseconds.toDouble().clamp(
                            0.0,
                            duration.inMilliseconds > 0
                                ? duration.inMilliseconds.toDouble()
                                : 1.0,
                          ),
                    secondaryTrackValue: live
                        ? 1.0
                        : buffer.inMilliseconds.toDouble().clamp(
                            0.0,
                            duration.inMilliseconds > 0
                                ? duration.inMilliseconds.toDouble()
                                : 1.0,
                          ),
                    onChangeStart: (e) {
                      seeking = true;
                      _seekStartedAt = DateTime.now();
                      widget.onSeekStart?.call();
                    },
                    onChanged: !live && duration.inMilliseconds > 0
                        ? (e) {
                            setState(() {
                              position = Duration(milliseconds: e ~/ 1);
                            });
                          }
                        : null,
                    onChangeEnd: (e) {
                      seeking = false;
                      _seekStartedAt = null;
                      if (!live) {
                        widget.player.seek(Duration(milliseconds: e ~/ 1));
                      }
                      widget.onSeekEnd?.call();
                    },
                  ),
                ),
              ),
              if (live)
                // §726: same accent LiveBadge as cards/bar.
                SizedBox(
                  width: timeWidth,
                  child: const Center(child: LiveBadge()),
                )
              else
                time(duration),
              if (widget.showFullscreen) ...[
                const SizedBox(width: 4),
                InkWell(
                  onTap: Navigator.of(context).maybePop,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      Icons.fullscreen_exit,
                      size: 24,
                      color:
                          widget.foregroundColor ??
                          Theme.of(context).iconTheme.color,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
    // §1443: the bar's InkWells (volume, fullscreen
    // exit) need a Material ancestor even on stages
    // and shell overlays that bring none.
    final Widget material = Material(
      type: MaterialType.transparency,
      child: bar,
    );
    return widget.safeArea ? SafeArea(child: material) : material;
  }
}

const Duration videoSeekStep = Duration(seconds: 10);

Duration videoSeekTarget({
  required Duration position,
  required Duration duration,
  required Duration offset,
}) {
  final target = position + offset;
  if (target < Duration.zero) return Duration.zero;
  if (duration > Duration.zero && target > duration) return duration;
  return target;
}

String videoTime(Duration duration) {
  final String minutes = duration.inMinutes
      .remainder(60)
      .toString()
      .padLeft(2, '0');
  final String seconds = duration.inSeconds
      .remainder(60)
      .toString()
      .padLeft(2, '0');
  if (duration.inHours > 0) return '${duration.inHours}:$minutes:$seconds';
  return '$minutes:$seconds';
}

enum VideoResolution {
  standard,
  high,
  full,
  ultra,
  source;

  String get title => switch (this) {
    VideoResolution.standard => 'Standard (480p)',
    VideoResolution.high => 'High (720p)',
    VideoResolution.full => 'Full (1080p)',
    VideoResolution.ultra => 'Ultra (4K)',
    VideoResolution.source => 'Source',
  };

  int get pixels => switch (this) {
    VideoResolution.standard => 640 * 480,
    VideoResolution.high => 1280 * 720,
    VideoResolution.full => 1920 * 1080,
    VideoResolution.ultra => 3840 * 2160,
    VideoResolution.source => 4096 * 2160,
  };
}

/// §632: a mounted video surface leases its player.
/// Sideways pool pages build neighbours too; eviction
/// unloading a player whose Video texture was still
/// mounted closed the Windows/Heronite exe outright.
/// Leased players are never evicted/unloaded.
class LeasedVideo extends StatefulWidget {
  const LeasedVideo({
    super.key,
    required this.player,
    this.fill = Colors.transparent,
    this.controls,
    this.pauseUponEnteringBackgroundMode = false,
    this.fit = BoxFit.contain,
    this.alignment = Alignment.center,
  });

  final VideoPlayer player;
  final Color fill;
  final dynamic controls;
  final bool pauseUponEnteringBackgroundMode;

  /// §636: surfaces whose box is not the video's own
  /// aspect (playback-bar background, reference tiles)
  /// pass [BoxFit.cover] so the video fills the whole
  /// box like a cover image; detail/fullscreen boxes
  /// keep the default contain.
  final BoxFit fit;
  final Alignment alignment;

  @override
  State<LeasedVideo> createState() => _LeasedVideoState();
}

class _LeasedVideoState extends State<LeasedVideo> {
  @override
  void initState() {
    super.initState();
    VideoService.acquirePlayer(widget.player);
  }

  @override
  void didUpdateWidget(LeasedVideo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.player, widget.player)) {
      VideoService.releasePlayer(oldWidget.player);
      VideoService.acquirePlayer(widget.player);
    }
  }

  @override
  void dispose() {
    VideoService.releasePlayer(widget.player);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    try {
      return Video(
        controller: widget.player.controller,
        fill: widget.fill,
        controls: widget.controls,
        pauseUponEnteringBackgroundMode: widget.pauseUponEnteringBackgroundMode,
        fit: widget.fit,
        alignment: widget.alignment,
      );
    } on Object {
      // §632: honest placeholder, never take the app down.
      return const ColoredBox(
        color: Colors.black,
        child: Center(
          child: Icon(Icons.videocam_off_outlined, color: Colors.white54),
        ),
      );
    }
  }
}

/// §790 (Okami 2026-12-20 01:24 CST: fullscreen not
/// centered after rotating — video stuck top-left with
/// black only on the right/bottom): the largest 16:9
/// box that fits [available], so the fullscreen embed
/// can be explicitly centered at the rotated size
/// instead of keeping its portrait geometry.
Size embeddedFullscreenBoxSize(Size available, {double aspectRatio = 16 / 9}) {
  if (!available.width.isFinite ||
      !available.height.isFinite ||
      available.isEmpty ||
      !aspectRatio.isFinite ||
      aspectRatio <= 0) {
    return available;
  }
  double width = available.width;
  double height = width / aspectRatio;
  if (height > available.height) {
    height = available.height;
    width = height * aspectRatio;
  }
  return Size(width, height);
}

/// §685: embedded viewer for an embed/episode page
/// (Hanime/HentaiLa/Hentai Haven/Anikoto episode,
/// Twitch/Kick/YouTube/Vimeo/Picarto embed): the page
/// itself loads in the app's WebView so its own player
/// plays — never the native bar/detail player, which
/// cannot play HTML (Okami tablet Hanime episode:
/// "Video did not play"). §852 (Okami 2026-12-21
/// 14:26 CST, desktop Bilibili: «En escritorio no
/// carga el reproductor ni siquiera»): Windows/Linux
/// have no webview_flutter widget and this used to
/// paint a black placeholder icon forever. Desktop
/// now opens the same embed/episode in the native
/// browser window (WebView2/WebKitGTK, §831 stack),
/// one window per video shared by detail/fullscreen/
/// playlist surfaces, and the stage says so with
/// Play/reopen and honest errors — never silent black.
/// §852: one native player window per video URL on
/// desktop, reference-counted by the surfaces showing
/// it (detail under fullscreen, playlist, media
/// viewer): entering fullscreen never opens a second
/// window or double audio, and the window closes when
/// the last surface leaves. Closing it by hand leaves
/// the stage with a Play button, never an auto-reopen
/// loop.
class _DesktopEmbedWindow {
  Webview? webview;
  int refs = 0;
  bool opening = false;
  bool open = false;
  bool userClosed = false;
  String? error;
  Timer? isolateTimer;
  HttpServer? wrapperServer;
  final ValueNotifier<int> version = ValueNotifier<int>(0);

  void bump() => version.value++;
}

final Map<String, _DesktopEmbedWindow> _desktopEmbedWindows = {};

/// §895: one integrated native player per video URL
/// on desktop, reference-counted like the §852
/// window: detail under fullscreen shares the very
/// player (no restart, no double audio), and the
/// last surface leaving unloads it. A failed
/// resolution marks [failed] and the surface falls
/// back to the §852 separate window.
class _DesktopIntegratedPlayer {
  VideoPlayer? player;
  int refs = 0;
  bool resolving = false;
  bool failed = false;

  /// §971: two mute surfaces drive this player —
  /// the bar's embed mute and the detail/expanded
  /// VideoBar global mute. Either one silences it;
  /// unmuting one never unmutes the other.
  bool mutedByEmbed = false;
  bool mutedByGlobal = false;

  void applyVolume() {
    final VideoPlayer? current = player;
    if (current == null) return;
    unawaited(current.setVolume(mutedByEmbed || mutedByGlobal ? 0 : 100));
  }

  /// §896: load-error watch that falls back to the
  /// §852 window when a resolved stream never plays.
  StreamSubscription<String>? errorSub;
  final ValueNotifier<int> version = ValueNotifier<int>(0);

  void bump() {
    version.value++;
    // §1078: the playback bar re-resolves its player.
    _bumpIntegratedPlayers();
  }
}

final Map<String, _DesktopIntegratedPlayer> _desktopIntegratedPlayers = {};

/// §1078: bumped whenever an integrated player is
/// acquired, resolved, failed or released, so the
/// playback bar re-resolves the sounding player
/// instead of staying bound to the instance a
/// fullscreen surface released on exit (bar frozen
/// at 00:23 while the detail played on at 00:27,
/// Okami 2026-12-26 11:37 CST).
final ValueNotifier<int> integratedPlayersVersion = ValueNotifier<int>(0);

void _bumpIntegratedPlayers() => integratedPlayersVersion.value++;

/// §1221: enroll pulse — the playback bar
/// re-resolves the sounding integrated player
/// after the expanded stage releases its surface,
/// so its timeline never stays on the released
/// instance while the detail plays on.
void notifyIntegratedPlayersChanged() => _bumpIntegratedPlayers();

/// §1078 (Okami 2026-12-26 11:36 CST, Anikoto PC:
/// «La barra de reproducción sigue sin estar
/// sincronizada correctamente con el contenido» —
/// detail bar 00:27, playback bar 00:23): §1067 made
/// every bar read its player's real position, yet the
/// bars still disagreed, so they were not reading the
/// same player. The registry was keyed by the exact
/// URL string: the detail surface and the session/
/// expanded surface carry the same episode under URL
/// variants (language/server/token query, trailing
/// slash), each variant created its own integrated
/// player, and each bar faithfully showed its own
/// player's clock. One work, one player: the registry
/// key is the work identity — host + path, keeping
/// only query params that name a different work
/// (YouTube `v`, Bilibili part `p`, explicit ids) and
/// dropping volatile ones (lang, server, token…).
String integratedPlayerKey(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return url.trim();
  String path = uri.path.toLowerCase();
  if (path.length > 1 && path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  const Set<String> significant = {'v', 'p', 'id', 'video', 'episode', 'ep'};
  final List<String> kept = [
    for (final MapEntry<String, String> e in uri.queryParameters.entries)
      if (significant.contains(e.key.toLowerCase()))
        '${e.key.toLowerCase()}=${e.value}',
  ]..sort();
  final String base = '${uri.host.toLowerCase()}$path';
  return kept.isEmpty ? base : '$base?${kept.join('&')}';
}

/// §963: the native integrated player sounding for
/// [url], so the playback bar can show its real
/// time/timeline instead of the embed host row
/// (anipm.pk with no title/time/line under an
/// Anikoto detail, Okami 2026-12-24 12:03 CST).
/// §1078: looked up by work identity, so a URL
/// variant of the sounding episode finds the very
/// player the detail bar reads.
VideoPlayer? integratedPlayerForUrl(String url) =>
    _desktopIntegratedPlayers[integratedPlayerKey(url)]?.player;

/// §971: drive the integrated player's mute flags
/// directly (bar embed mute / global mute), so the
/// button works even when the registered embed
/// control belongs to a surface whose WebView
/// controller exists and its JS never reaches the
/// native player that is actually sounding.
void setIntegratedPlayerMuted(String url, {bool? embed, bool? global}) {
  final _DesktopIntegratedPlayer? entry =
      _desktopIntegratedPlayers[integratedPlayerKey(url)];
  if (entry == null) return;
  if (embed != null) entry.mutedByEmbed = embed;
  if (global != null) entry.mutedByGlobal = global;
  entry.applyVolume();
}

/// §971 test seam: register a fake integrated
/// player so mute routing is provable without a
/// resolved stream.
@visibleForTesting
void debugRegisterIntegratedPlayer(String url, VideoPlayer player) {
  final _DesktopIntegratedPlayer entry = _desktopIntegratedPlayers.putIfAbsent(
    integratedPlayerKey(url),
    _DesktopIntegratedPlayer.new,
  );
  entry.player = player;
}

@visibleForTesting
void debugClearIntegratedPlayers() => _desktopIntegratedPlayers.clear();

/// §904 (Okami 2026-12-22 00:23 CST probando §901,
/// Anikoto Beastars ep. 1: «No me deja arrastrar la
/// opcion de subtitulos para elegir el idioma», menú
/// Captions del player abierto con la lista de
/// idiomas): el WebView del player no declaraba
/// gesture recognizers, así que el arrastre vertical
/// lo ganaba la página de detalle que lo contiene y
/// la lista de idiomas del player nunca se movía
/// (igual la barra de seek y cualquier menú
/// arrastrable del player, en detalle, playlist y
/// bookmarks). El player reclama sus arrastres
/// vertical y horizontal; la página se sigue
/// desplazando desde fuera del escenario del video,
/// como en cualquier player incrustado.
Set<Factory<OneSequenceGestureRecognizer>> embeddedPlayerGestureRecognizers() =>
    {
      Factory<VerticalDragGestureRecognizer>(
        () => VerticalDragGestureRecognizer(),
      ),
      Factory<HorizontalDragGestureRecognizer>(
        () => HorizontalDragGestureRecognizer(),
      ),
    };

class EmbeddedPagePlayer extends StatefulWidget {
  const EmbeddedPagePlayer({
    super.key,
    required this.url,
    this.controlScope,
    this.embedShouldPlay,
    this.embedMuted,
    this.fill = false,
    this.fillBottomInset = 0,
    this.fillBackgroundUrl = '',
    this.onFillActivity,
  });

  final String url;

  /// §698: playback-session scope (panel/tab) whose bar
  /// controls this embed; null still registers under the
  /// primary window.
  final Object? controlScope;

  /// §698: session pause/mute state, applied when the
  /// page finishes loading so expanding a paused stream
  /// does not autoplay over the bar's pause.
  final bool Function()? embedShouldPlay;
  final bool Function()? embedMuted;

  /// §698: fullscreen surface — the WebView fills its
  /// area, no aspect box or open-externally row.
  final bool fill;

  /// §951: bottom reserve inside the fill stage for
  /// the transparent playback bar floating over the
  /// one general blurred background (chips sit above
  /// it, never under the bar or over subtitles).
  final double fillBottomInset;

  /// §951: poster/thumbnail for the one general
  /// blurred background when no native frame is
  /// capturable (WebView fallback — Anikoto «no esta
  /// funcionando el blur»): blurred poster, never
  /// plain black.
  final String fillBackgroundUrl;

  /// §1102: pointer activity on the fill stage (tap or
  /// hover), so the owning fullscreen page can reveal
  /// its bottom interface and reschedule the
  /// inactivity hide (Hanimu controls + bar).
  final VoidCallback? onFillActivity;

  @override
  State<EmbeddedPagePlayer> createState() => _EmbeddedPagePlayerState();
}

class _EmbeddedPagePlayerState extends State<EmbeddedPagePlayer> {
  WebViewController? _controller;

  /// §748 (Okami 2026-12-19 22:57 CST: AniPM episode
  /// black forever): if no visible player mounts
  /// shortly after the page finishes, say so with
  /// Retry instead of an eternal black box.
  bool _playerStalled = false;
  Timer? _stallTimer;

  /// §1097: Hanimu official embed state, fed by the
  /// postMessage bridge (JavaScriptChannel on mobile,
  /// drained queue on the desktop inline stage). The
  /// controls row below the stage and the published
  /// [EmbedPlayerControls.stateFor] read this one truth;
  /// nothing is ever drawn over the video rectangle.
  EmbedPlayerState? _hanimuState;
  String? _hanimuError;
  double? _hanimuDragSeconds;
  bool _hanimuReadyLogged = false;
  int _hanimuHelloTries = 0;
  InlineDesktopWebViewController? _hanimuInlineController;
  HttpServer? _hanimuInlineServer;
  String? _hanimuInlineUrl;
  Timer? _hanimuPollTimer;

  static final Logger _hanimuLogger = Logger('HanimuPlayer');

  bool get _isHanimu => isHanimuPlayerUrl(_url);

  /// §1097: desktop Hanimu plays inside the app on the
  /// §1094/§1095 inline stage (loopback wrapper page,
  /// same bridge HTML as mobile) — never a stream
  /// extraction, never the §852 window unless the
  /// inline surface itself falls back to it on Linux.
  bool get _hanimuDesktopInline =>
      philomenaDesktopWebView && _isHanimu && inlineDesktopWebViewSupported;

  /// §1097: desktop without the inline surface (Linux
  /// embedding unavailable) keeps the honest §852
  /// window with the same bridge wrapper — never the
  /// sign-in fallback copy, never extraction.
  bool get _hanimuDesktopWindow =>
      philomenaDesktopWebView && _isHanimu && !_hanimuDesktopInline;

  /// §951 (Okami 2026-12-24 10:04 CST Android Anikoto
  /// fullscreen: chips de subtítulos persistentes):
  /// in the fill surfaces (flechita expandida y
  /// pantalla completa, mismo diseño Figma §936) the
  /// episode choice chips auto-hide with the rest of
  /// the interface and a tap brings them back; they
  /// never sit permanently over/under the stage.
  bool _fillChromeVisible = true;
  Timer? _fillChromeTimer;

  /// §1129: last hover position that counted as
  /// activity; hover synthesized at the same spot
  /// by the hide's layout shift does not reveal.
  Offset? _lastFillHoverPosition;

  void _scheduleFillChromeHide() {
    if (!widget.fill) return;
    _fillChromeTimer?.cancel();
    _fillChromeTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _fillChromeVisible = false);
    });
  }

  void _revealFillChrome() {
    if (!widget.fill) return;
    if (!_fillChromeVisible) {
      setState(() => _fillChromeVisible = true);
    }
    _scheduleFillChromeHide();
  }

  void _armStallProbe() {
    _stallTimer?.cancel();
    if (!isEpisodePageUrl(_url)) return;
    // §836 (Okami 2026-12-20 22:33-22:34 CST: AniPM
    // episode black, then «The player did not start»):
    // AniPM mounts its player only after playback
    // bootstrap + settlar session, which on a slow
    // connection outlives a single 12 s probe — the
    // stall overlay then covered a player that was
    // still coming. Probe repeatedly for 45 s; only a
    // player that never mounts is stalled, and one
    // that mounts late clears the overlay.
    int probes = 0;
    _stallTimer = Timer.periodic(const Duration(seconds: 3), (timer) async {
      probes++;
      final WebViewController? controller = _controller;
      if (controller == null || !mounted) {
        timer.cancel();
        return;
      }
      bool mountedPlayer = false;
      try {
        final Object result = await controller.runJavaScriptReturningResult(
          'Array.prototype.some.call('
          'document.querySelectorAll("video, iframe"),'
          'function(el){var r=el.getBoundingClientRect();'
          'return r.width>200&&r.height>100;})',
        );
        mountedPlayer = '$result' == 'true';
      } on Object {
        mountedPlayer = false;
      }
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (mountedPlayer) {
        timer.cancel();
        if (_playerStalled) setState(() => _playerStalled = false);
      } else if (probes >= 15) {
        timer.cancel();
        setState(() => _playerStalled = true);
      }
    });
  }

  /// §698: bar play/pause/mute for this WebView. The
  /// embed page itself is loaded (player.twitch.tv,
  /// YouTube embed, episode page), so its <video>
  /// elements answer directly; a cross-origin iframe
  /// player inside an episode page cannot be reached
  /// from here and keeps its own controls.
  late final EmbedPlayerControl _control =
      ({bool? play, bool? muted, double? seekToSeconds, double? volume}) async {
        // §1097: Hanimu answers only its official
        // postMessage protocol — the cross-origin iframe
        // has no reachable <video> and no stream is ever
        // extracted. Play/pause/mute/seek/volume all ride
        // the bridge; setVolume does not unmute on the
        // site, so raising volume from muted unmutes first.
        if (_isHanimu) {
          if (play != null) {
            await _hanimuCommand(play ? 'play' : 'pause');
          }
          if (muted != null) {
            await _hanimuCommand(muted ? 'mute' : 'unmute');
          }
          if (seekToSeconds != null) {
            await _hanimuCommand('seek', [seekToSeconds]);
          }
          if (volume != null) {
            final double level = volume.clamp(0, 1);
            if (level > 0 && (_hanimuState?.muted ?? false)) {
              await _hanimuCommand('unmute');
            }
            await _hanimuCommand('setVolume', [level]);
          }
          return;
        }
        final WebViewController? controller = _controller;
        // §971: the integrated native player is the one
        // sounding whenever it resolved — drive it first,
        // even when a WebView controller also exists on
        // this surface (its JS mute never reached mpv,
        // so the bar mute painted off and kept sounding).
        final VideoPlayer? integrated = _desktopIntegrated?.player;
        if (integrated != null) {
          if (play != null) {
            if (play) {
              await integrated.play();
            } else {
              await integrated.pause();
            }
          }
          if (muted != null) {
            setIntegratedPlayerMuted(_url, embed: muted);
          }
          if (controller == null) return;
        }
        if (controller == null) {
          // §852: desktop bar play/pause/mute drives the
          // native player window's <video> elements.
          final Webview? window = _desktopWindow?.webview;
          if (window == null) return;
          final String playJs = play == null
              ? ''
              : play
              ? 'v.play().catch(function(){});'
              : 'v.pause();';
          final String muteJs = muted == null ? '' : 'v.muted=${muted};';
          try {
            await window.evaluateJavaScript(
              'document.querySelectorAll("video").forEach(function(v){'
              '$playJs$muteJs});',
            );
          } on Object {
            // Window closed / page still loading.
          }
          return;
        }
        final String playJs = play == null
            ? ''
            : play
            ? 'v.play().catch(function(){});'
            : 'v.pause();';
        final String muteJs = muted == null ? '' : 'v.muted=${muted};';
        try {
          await controller.runJavaScript(
            'document.querySelectorAll("video").forEach(function(v){'
            '$playJs$muteJs});',
          );
        } on Object {
          // Page still loading / no video element yet: the
          // onPageFinished apply below reasserts the state.
        }
      };

  /// §1097: one official-protocol command through
  /// whichever surface hosts the wrapper page (mobile
  /// WebView, desktop inline stage, §852 window).
  Future<void> _hanimuCommand(
    String method, [
    List<Object?> args = const [],
  ]) async {
    final String js =
        'window.__fluffyHanimuPost && '
        'window.__fluffyHanimuPost(${jsonEncode(hanimuEmbedCommandJson(method, args: args))});';
    try {
      final InlineDesktopWebViewController? inline = _hanimuInlineController;
      if (inline != null) {
        await inline.evaluateJavaScript(js);
        return;
      }
      final WebViewController? controller = _controller;
      if (controller != null) {
        await controller.runJavaScript(js);
        return;
      }
      await _desktopWindow?.webview?.evaluateJavaScript(js);
    } on Object {
      // Page still loading; hello/ready reasserts state.
    }
  }

  /// §1097: bridge messages (events/replies) land here
  /// on every surface. State publishes to the registry
  /// and repaints the below-stage controls; an error
  /// event becomes an honest message under the stage,
  /// never a permanent black rectangle.
  void _onHanimuMessage(Object? raw) {
    if (!_isHanimu) return;
    final HanimuEmbedMessage? message = parseHanimuEmbedMessage(raw);
    if (message == null) return;
    final EmbedPlayerState? state = message.state;
    if (state != null) {
      EmbedPlayerControls.publishState(
        scope: widget.controlScope,
        url: _url,
        state: state,
      );
    }
    if (message.event == 'error') {
      final String code = message.errorCode ?? 'media';
      _hanimuLogger.info('HanimuPlayer leg', {'outcome': 'error-$code'});
      if (mounted) {
        setState(() {
          if (state != null) _hanimuState = state;
          _hanimuError = code == 'not_found'
              ? 'This video is no longer available on Hanimu.'
              : 'Hanimu could not play this video.';
        });
      }
      return;
    }
    final bool firstReady =
        !_hanimuReadyLogged &&
        (message.event == 'ready' ||
            message.event == 'canplay' ||
            (state?.ready ?? false));
    if (firstReady) {
      _hanimuReadyLogged = true;
      _hanimuLogger.info('HanimuPlayer leg', {'outcome': 'ready'});
      // Opening a detail plays, like every sibling
      // embed — unless the bar already paused/muted it.
      final bool shouldPlay = widget.embedShouldPlay?.call() ?? true;
      if (shouldPlay) {
        unawaited(_hanimuCommand('play'));
      } else {
        unawaited(_hanimuCommand('pause'));
      }
      if (widget.embedMuted?.call() ?? false) {
        unawaited(_hanimuCommand('mute'));
      }
    }
    if (state == null || !mounted) return;
    final EmbedPlayerState? previous = _hanimuState;
    final bool visibleChange =
        previous == null ||
        previous.playing != state.playing ||
        previous.muted != state.muted ||
        previous.volume != state.volume ||
        previous.duration != state.duration ||
        previous.quality != state.quality ||
        previous.autoQuality != state.autoQuality ||
        previous.qualityHeights.length != state.qualityHeights.length ||
        previous.currentTime.floor() != state.currentTime.floor();
    if (visibleChange) {
      setState(() {
        _hanimuState = state;
        if (state.playing) _hanimuError = null;
      });
    } else {
      _hanimuState = state;
    }
  }

  /// §1097: desktop inline stage for Hanimu — the
  /// bridge wrapper served from loopback (a real
  /// embedding origin, like the §972 window wrapper)
  /// into the §1094/§1095 InlineDesktopWebView. Its
  /// own controller/server, so sign-in surfaces and
  /// their sessions are untouched. Events come back by
  /// draining the wrapper queue; hello retries until
  /// the player answers ready.
  void _acquireHanimuInline() {
    if (_hanimuInlineController != null) return;
    final InlineDesktopWebViewController controller =
        InlineDesktopWebViewController();
    _hanimuInlineController = controller;
    _hanimuHelloTries = 0;
    unawaited(() async {
      try {
        final HttpServer server = await HttpServer.bind(
          InternetAddress.loopbackIPv4,
          0,
        );
        if (!mounted || _hanimuInlineController != controller) {
          await server.close(force: true);
          return;
        }
        _hanimuInlineServer = server;
        final String html = hanimuEmbeddedIframePlayerHtml(
          embeddedPlayerUrlFor(_url),
        );
        server.listen((HttpRequest request) {
          request.response
            ..headers.contentType = ContentType.html
            ..write(html);
          request.response.close();
        });
        _hanimuInlineUrl = 'http://127.0.0.1:${server.port}/';
        if (mounted) setState(() {});
      } on Object {
        _hanimuLogger.info('HanimuPlayer leg', {'outcome': 'inline-error'});
        if (mounted) {
          setState(() {
            _hanimuError = 'The Hanimu player could not start.';
          });
        }
      }
    }());
    _startHanimuPoll();
  }

  void _startHanimuPoll() {
    _hanimuPollTimer?.cancel();
    _hanimuPollTimer = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => unawaited(_pollHanimuBridge()),
    );
  }

  Future<void> _pollHanimuBridge() async {
    if (!mounted) return;
    final InlineDesktopWebViewController? controller = _hanimuInlineController;
    final Webview? window = _desktopWindow?.webview;
    if (controller == null && window == null) return;
    if (!_hanimuReadyLogged && _hanimuHelloTries < 40) {
      _hanimuHelloTries++;
      await _hanimuCommand('hello');
    }
    try {
      const String drainJs =
          'window.__fluffyHanimuDrain ? '
          'window.__fluffyHanimuDrain() : "[]"';
      final Object? result = controller != null
          ? await controller.evaluateJavaScript(drainJs)
          : await window!.evaluateJavaScript(drainJs);
      Object? decoded = result;
      if (decoded is String) {
        try {
          decoded = jsonDecode(decoded);
        } on Object {
          return;
        }
      }
      if (decoded is String) {
        try {
          decoded = jsonDecode(decoded);
        } on Object {
          return;
        }
      }
      if (decoded is List) {
        for (final Object? entry in decoded) {
          _onHanimuMessage(entry);
        }
      }
    } on Object {
      // Stage still mounting; the next poll retries.
    }
  }

  /// §1097: leaving/closing silences Hanimu through
  /// the bridge first (pause + mute, no ghost audio),
  /// then the inline surface and its loopback server go.
  void _releaseHanimuInline({bool silence = true}) {
    _hanimuPollTimer?.cancel();
    _hanimuPollTimer = null;
    final InlineDesktopWebViewController? controller = _hanimuInlineController;
    _hanimuInlineController = null;
    _hanimuInlineUrl = null;
    final HttpServer? server = _hanimuInlineServer;
    _hanimuInlineServer = null;
    if (server != null) unawaited(server.close(force: true));
    if (controller == null) return;
    if (silence) {
      unawaited(() async {
        try {
          await controller.evaluateJavaScript(
            'window.__fluffyHanimuPost && '
            'window.__fluffyHanimuPost(${jsonEncode(hanimuEmbedCommandJson('pause'))});'
            'window.__fluffyHanimuPost && '
            'window.__fluffyHanimuPost(${jsonEncode(hanimuEmbedCommandJson('mute'))});',
          );
        } on Object {
          // Already gone; dispose below ends it anyway.
        }
        controller.dispose();
      }());
    } else {
      controller.dispose();
    }
  }

  /// §1097: pause + mute through the bridge before a
  /// surface leaves, whatever hosts the wrapper.
  void _silenceHanimu() {
    if (!_isHanimu) return;
    unawaited(_hanimuCommand('pause'));
    unawaited(_hanimuCommand('mute'));
  }

  /// §843: resolved Bilibili embeds (aid/cid filled
  /// from the view API) by opened URL, so detail ->
  /// fullscreen -> back does not refetch per surface.
  static final Map<String, String> _bilibiliResolved = {};

  /// §894: resolved AniPM settlar embeds by opened
  /// URL, same reason as [_bilibiliResolved].
  static final Map<String, String> _aniPmResolved = {};

  /// §898: resolved Anikoto megaplay embeds by opened
  /// URL, same reason as [_bilibiliResolved].
  static final Map<String, String> _anikotoResolved = {};
  int _loadGeneration = 0;

  /// §900: sub/dub + subtitle-language choices, shared
  /// by every surface of the same AniPM/Anikoto episode
  /// (detail under fullscreen, playlist, bookmarks):
  /// the choice made on one surface is the version the
  /// others open/reload with. Subtitle choice is a
  /// track label, '' for off, absent for the player's
  /// own default.
  static final Map<String, String> _langChoices = {};
  static final Map<String, String> _subtitleChoices = {};

  /// §907: subtitle sync offset in seconds by
  /// episode choice key + version («key:sub» /
  /// «key:dub») — the dub cut that desyncs Anikoto
  /// captions is per version, so sub keeps its own
  /// (usually zero) offset. Absent means no shift.
  static final Map<String, double> _subtitleOffsets = {};
  static final Map<String, ({bool sub, bool dub})> _langAvailability = {};
  static final Map<String, List<EpisodeSubtitleTrack>> _subtitleTracks = {};
  static final ValueNotifier<int> _choiceVersion = ValueNotifier<int>(0);

  /// §900: the episode URL this surface actually plays
  /// (widget.url rewritten to the chosen version).
  late String _url;
  int _resumeSeconds = 0;
  String? _desktopWindowKey;
  String? _desktopIntegratedKey;

  String _chosenUrl(String url) {
    final String? key = episodeLangChoiceKey(url);
    final String? choice = key == null ? null : _langChoices[key];
    return choice == null ? url : episodeUrlWithLang(url, choice);
  }

  /// §920 (Okami 2026-12-22 10:13 CST, §918 desktop:
  /// «estan tardando mas en abrir los videos»): one
  /// overall deadline per embed leg. Each leg used to
  /// carry three stacked 8 s timeouts (connect, close,
  /// body), so a slow-but-not-dead leg could burn ~24 s
  /// before the next leg — or the §852 fallback — even
  /// started, and resolution is a chain of these legs.
  /// The whole request now answers or fails in 8 s.
  /// §923: shared guest cookie jar for embed legs
  /// (Bilibili buvid pattern, Okami reference
  /// 2026-12-22 11:05 CST) — page-set clearance/
  /// session cookies ride the API legs after them.
  static final Map<String, Map<String, String>> _embedCookieJar = {};

  Future<String?> _fetchEmbedBody(
    String url, {
    String? referer,
    Map<String, String> extraHeaders = const {},
    String? userAgent,
    Map<String, Object?>? postBody,
  }) async {
    final HttpClient client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8);
    try {
      return await () async {
        final Uri uri = Uri.parse(url);
        final HttpClientRequest request = postBody == null
            ? await client.getUrl(uri)
            : await client.postUrl(uri);
        final String? jarCookie = embedCookieHeader(_embedCookieJar, uri.host);
        if (jarCookie != null &&
            !extraHeaders.containsKey(HttpHeaders.cookieHeader)) {
          request.headers.set(HttpHeaders.cookieHeader, jarCookie);
        }
        request.headers.set(
          HttpHeaders.userAgentHeader,
          userAgent ??
              'Mozilla/5.0 (Linux; Android 14) '
                  'AppleWebKit/537.36 (KHTML, like Gecko) '
                  'Chrome/131.0 Mobile Safari/537.36',
        );
        if (referer != null) {
          request.headers.set(HttpHeaders.refererHeader, referer);
        }
        if (postBody != null) {
          request.headers.contentType = ContentType.json;
        }
        extraHeaders.forEach(request.headers.set);
        if (postBody != null) request.write(jsonEncode(postBody));
        final HttpClientResponse response = await request.close();
        // §923: capture guest cookies for later legs
        // on this host family, whatever the status —
        // a challenge/page answer is exactly where
        // clearance cookies are set. Never logged.
        final List<String> setCookies =
            response.headers[HttpHeaders.setCookieHeader] ?? const [];
        if (setCookies.isNotEmpty) {
          final Map<String, String> hostJar = _embedCookieJar.putIfAbsent(
            uri.host.toLowerCase(),
            () => {},
          );
          for (final String setCookie in setCookies) {
            final String? pair = embedCookiePair(setCookie);
            if (pair == null) continue;
            final int eq = pair.indexOf('=');
            hostJar[pair.substring(0, eq)] = pair.substring(eq + 1);
          }
        }
        if (response.statusCode != 200) return null;
        return response.transform(utf8.decoder).join();
      }().timeout(const Duration(seconds: 8));
    } on Object {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// §894: one bounded guest JSON GET for embed
  /// resolution; null on any failure, never a hang.
  Future<Object?> _fetchEmbedJson(
    String url,
    String referer, {
    Map<String, String> extraHeaders = const {},
    String? userAgent,
  }) async {
    final String? body = await _fetchEmbedBody(
      url,
      referer: referer,
      userAgent: userAgent,
      extraHeaders: {
        HttpHeaders.acceptHeader: 'application/json',
        ...extraHeaders,
      },
    );
    if (body == null) return null;
    try {
      return jsonDecode(body);
    } on Object {
      return null;
    }
  }

  /// §896: the guest buvid pair Bilibili's view API
  /// demands (bare view = HTTP 412, verified live
  /// guest 2026-12-21), fetched once from the site's
  /// own finger/spi route and shared by every
  /// Bilibili leg. Null when spi fails — legs then go
  /// bare and fall back exactly as before, never hang.
  static Future<String?>? _bilibiliBuvid;

  Future<String?> _bilibiliBuvidCookie() {
    return _bilibiliBuvid ??= () async {
      final String? cookie = bilibiliBuvidCookieFromSpi(
        await _fetchEmbedJson(bilibiliBuvidSpiUrl, 'https://www.bilibili.com/'),
      );
      // A failed spi must not poison the session: the
      // next video retries it.
      if (cookie == null) _bilibiliBuvid = null;
      return cookie;
    }();
  }

  /// §896: one Bilibili API leg with the guest buvid
  /// cookies; bounded like every embed leg.
  Future<Object?> _fetchBilibiliJson(String url, String referer) async {
    final String? cookie = await _bilibiliBuvidCookie();
    return _fetchEmbedJson(
      url,
      referer,
      extraHeaders: {if (cookie != null) 'Cookie': cookie},
    );
  }

  /// §916 (Okami 2026-12-22 02:02 CST, §914 desktop:
  /// «Bilibili ya no reproduce en escritorio», black
  /// stage 00:00/00:00): probe one durl mirror with
  /// the exact header shape mpv will send
  /// (mediaHttpHeaders) and a one-byte range. Returns
  /// the HTTP status, or null when the probe itself
  /// could not run (timeout/network — inconclusive,
  /// never treated as a refusal).
  Future<int?> _probeBilibiliStream(String stream) => _probeIntegratedStream(
    stream,
    mediaHttpHeaders(stream) ?? const <String, String>{},
  );

  /// §1247: the §916 one-byte range probe with an
  /// explicit header shape — YouTube's googlevideo
  /// pair rides the iOS agent mpv will send
  /// (integratedStreamHeaders), not host-shaped
  /// media headers. Status, or null when the probe
  /// itself could not run (inconclusive).
  Future<int?> _probeIntegratedStream(
    String stream,
    Map<String, String> headers,
  ) async {
    final HttpClient client = HttpClient();
    try {
      final HttpClientRequest request = await client
          .getUrl(Uri.parse(stream))
          .timeout(const Duration(seconds: 4));
      headers.forEach(request.headers.set);
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-0');
      final HttpClientResponse response = await request.close().timeout(
        const Duration(seconds: 4),
      );
      await response.drain<void>().timeout(const Duration(seconds: 4));
      return response.statusCode;
    } on Object {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// §916: first durl mirror that answers the probe;
  /// a mirror family refusing this viewer (403) no
  /// longer strands a black stage while playurl's
  /// backup mirror serves. Every mirror explicitly
  /// refusing returns null, so the §852 window plays
  /// it at once instead of after the load watchdog;
  /// an inconclusive probe keeps the primary.
  Future<String?> _pickBilibiliStream(List<String> candidates) async {
    // §920: probe the mirrors in parallel — sequential
    // probing paid up to 4 s per refusing mirror before
    // the backup that serves was even asked. The pick
    // stays in playurl order: first candidate that
    // answers wins, all-refused still falls back at
    // once, inconclusive still keeps the primary.
    final List<int?> statuses = await Future.wait([
      for (final String candidate in candidates)
        _probeBilibiliStream(candidate),
    ]);
    bool refused = candidates.isNotEmpty;
    for (int i = 0; i < candidates.length; i++) {
      final int? status = statuses[i];
      _bilibiliLogger.info('BilibiliIntegrated mirror probe', {
        'host': Uri.tryParse(candidates[i])?.host ?? '',
        'status': status ?? 'inconclusive',
      });
      if (status == 200 || status == 206) return candidates[i];
      if (status == null) refused = false;
    }
    return refused ? null : candidates.firstOrNull;
  }

  /// §894 (HAR anipm-open-episode de Okami,
  /// 2026-12-21): an AniPM episode resolves its
  /// settlar embed through the site's own guest API
  /// (playback-bootstrap → settlar/session) instead
  /// of loading the full SPA page that stayed black.
  /// Any failure returns null and the caller falls
  /// back to the episode page, never a black stage
  /// from the resolution itself.
  /// §919 (Okami 2026-12-22 09:51 CST, §918 desktop:
  /// «Algo paso, ya no se reproduce anipm en
  /// escritorio otra vez, y sigue sin estar embeded»,
  /// black anipm.pk window): that window title is
  /// the proof the embed resolution itself returned
  /// null twice — integrated stage and §852 fallback
  /// both — so the fallback launched the SPA episode
  /// page, which never mounts in WebKitGTK (§896
  /// sign-in black). In §914 the same fallback
  /// launched the resolved settlar embed and played;
  /// bootstrap/session still answer 200 guest live
  /// from the VM (verified 2026-12-22), so on
  /// Okami's desktop the plain Dart legs are the
  /// ones being refused or timing out, with no
  /// second route. Two fixes, shared by every
  /// surface: the resolution is one in-flight leg
  /// per episode (stage + subtitle probe used to
  /// race duplicate bootstrap/session pairs at the
  /// same moment, §915's session sharing one step
  /// earlier), and a failed Dart pair retries from
  /// the hidden web session standing on the episode
  /// page (§906/§911 transport, §902-silenced),
  /// whose browser fetch passes where Dart is
  /// refused. The leg outcome is logged without
  /// URLs/tokens.
  static final Map<String, Future<String?>> _aniPmEmbedInFlight = {};

  /// §923: HLS the episode page itself named to the
  /// hidden probe when no settlar embed could be
  /// resolved — the integrated stage plays it even
  /// though the fallback window cannot use it.
  static final Map<String, String> _aniPmProbedStreams = {};

  Future<String?> _resolvedAniPmEmbedUrl(String url) {
    if (aniPmPlaybackBootstrapUrl(url) == null) {
      return Future.value(null);
    }
    final String? cached = _aniPmResolved[url];
    if (cached != null) return Future.value(cached);
    return _aniPmEmbedInFlight.putIfAbsent(url, () async {
      try {
        return await _resolvedAniPmEmbedUrlOnce(url);
      } finally {
        _aniPmEmbedInFlight.remove(url);
      }
    });
  }

  Future<String?> _resolvedAniPmEmbedUrlOnce(String url) async {
    final String? bootstrapUrl = aniPmPlaybackBootstrapUrl(url);
    if (bootstrapUrl == null) return null;

    void recordAvailability(Object? bootstrap) {
      // §900: the bootstrap names which versions exist.
      final availability = aniPmAvailabilityFromBootstrap(bootstrap);
      final String? choiceKey = episodeLangChoiceKey(url);
      if (availability != null && choiceKey != null) {
        _langAvailability[choiceKey] = (
          sub: availability.sub,
          dub: availability.dub,
        );
      }
    }

    Future<String?> fromBootstrap(Object? bootstrap) async {
      recordAvailability(bootstrap);
      final String? sessionUrl = aniPmSettlarSessionUrl(url, bootstrap);
      if (sessionUrl == null) return null;
      return aniPmEmbedUrlFromSession(
        await _fetchEmbedJson(sessionUrl, 'https://anipm.pk/'),
      );
    }

    String? embed = await fromBootstrap(
      await _fetchEmbedJson(bootstrapUrl, 'https://anipm.pk/'),
    );
    String leg = 'direct';
    if (embed == null) {
      // §923 Bilibili reference: prime the guest
      // cookies from the episode page itself, then
      // retry the deterministic Dart pair with them
      // riding the shared jar — before any hidden
      // session leg. Failure-path only, no latency
      // added when the direct pair answers.
      leg = 'direct-primed';
      await _fetchEmbedText(url, url);
      embed = await fromBootstrap(
        await _fetchEmbedJson(bootstrapUrl, 'https://anipm.pk/'),
      );
    }
    if (embed == null) {
      final WebsiteJsonFetcher? fetcher = websiteJsonFetcher;
      // §950 (Okami 2026-12-24 09:59 CST Android:
      // «Anipm en android no quiere reproducir», black
      // detail then «The player did not start», log
      // only `direct no-embed`): the hidden-session
      // legs were desktop-gated, but Android mounts
      // the same hidden WebView in Streaming (§808)
      // and its fetcher/runner answer there too.
      // Direct Dart refused on the phone left no
      // second route and the SPA page never mounted
      // its player. The legs run wherever a fetcher
      // exists; desktop behavior is unchanged.
      if (fetcher != null) {
        leg = 'hidden-web-session';
        try {
          final Object? bootstrap = jsonDecode(
            await fetcher(
              pageUrl: url,
              url: bootstrapUrl,
            ).timeout(const Duration(seconds: 45)),
          );
          recordAvailability(bootstrap);
          final String? sessionUrl = aniPmSettlarSessionUrl(url, bootstrap);
          if (sessionUrl != null) {
            embed = aniPmEmbedUrlFromSession(
              jsonDecode(
                await fetcher(
                  pageUrl: url,
                  url: sessionUrl,
                ).timeout(const Duration(seconds: 45)),
              ),
            );
          }
        } on Object catch (error) {
          embed = null;
          leg = 'hidden-web-session-${hiddenSessionFailureOutcome(error)}';
        }
      }
    }
    if (embed == null) {
      // §923 (Okami 2026-12-22 11:01 CST, §922
      // desktop, full anipm.pk window playing behind
      // its resume overlay): both API legs still
      // named no embed on Okami's desktop, yet the
      // episode page itself mounts its player there.
      // Last leg, §915–§922 transport: stand the
      // hidden session on the episode page and read
      // the settlar iframe it framed (or an HLS it
      // requested, kept for the integrated stage).
      // A probed embed is cached like any resolved
      // one, so even the §852 fallback window then
      // launches only the player, never the page.
      final WebsitePageScriptRunner? runner = websitePageScriptRunner;
      if (runner != null) {
        leg = 'hidden-page-probe';
        try {
          final String answer = await _runProbeWithFastRetry(
            runner,
            pageUrl: url,
            script: aniPmEmbedProbeJs,
          );
          embed = aniPmEmbedFromProbe(answer);
          final String? probedStream = aniPmStreamFromProbe(answer);
          if (embed == null && probedStream != null) {
            _aniPmProbedStreams[url] = probedStream;
            leg = 'hidden-page-probe-stream';
          }
        } on Object catch (error) {
          embed = null;
          leg = 'hidden-page-probe-${hiddenSessionFailureOutcome(error)}';
        }
      }
    }
    _aniPmLogger.info('AniPmIntegrated embed leg', {
      'leg': leg,
      'outcome': embed != null
          ? 'embed'
          : _aniPmProbedStreams.containsKey(url)
          ? 'stream'
          : 'no-embed',
    });
    if (embed == null) return null;
    _aniPmResolved[url] = embed;
    return embed;
  }

  /// §906 (Okami 2026-12-22 00:35 CST, §901 desktop:
  /// «Se sigue reproduciendo por fuera y no embeded»,
  /// settlar player window playing fine): the
  /// embed-session leg is the one integrated step
  /// that never landed — bootstrap + settlar/session
  /// on anipm.pk answer the plain Dart client (the
  /// window opened the resolved embed), but
  /// embed.settlar.io answers that same client with
  /// a Cloudflare 403 (verified live guest
  /// 2026-12-22: bootstrap/session 200, embed-session
  /// 403 challenge HTML in the §896 HAR shape), while
  /// the real browser window passes. So on desktop a
  /// failed Dart leg retries from inside the hidden
  /// web session standing on the embed page itself
  /// (the TikTok/Kick §840/§856 transport): top-level
  /// navigation completes the challenge, the fetch is
  /// the embed page's own same-origin session boot,
  /// and §902 silence keeps that hidden page from
  /// sounding. Null on any failure — the §852 window
  /// stays the honest fallback, never a black stage.
  /// The outcome leg is logged without URLs/tokens so
  /// a still-failing desktop names its leg in the
  /// exported log. §915: the readiness probe read
  /// Cloudflare's JSD script on the solved embed page
  /// as an unsolved challenge, so this leg always
  /// timed out before fetching; the shared probe in
  /// furaffinity_web.dart excludes it now.
  /// §915: in-flight embed-session legs by embed URL.
  /// The integrated stage and the subtitle probe ask
  /// for the same session at the same moment; without
  /// sharing, both queued a hidden-session navigation
  /// behind each other and the second reload could
  /// outlive the budget even after §915's probe fix.
  static final Map<String, Future<Object?>> _aniPmSessionInFlight = {};

  Future<Object?> _fetchAniPmEmbedSession(String embed) {
    return _aniPmSessionInFlight.putIfAbsent(embed, () async {
      try {
        return await _fetchAniPmEmbedSessionOnce(embed);
      } finally {
        _aniPmSessionInFlight.remove(embed);
      }
    });
  }

  Future<Object?> _fetchAniPmEmbedSessionOnce(String embed) async {
    final String? api = aniPmEmbedSessionApiUrl(embed);
    if (api == null) return null;
    final Object? direct = await _fetchEmbedJson(
      api,
      embed,
      userAgent:
          'Mozilla/5.0 (X11; Linux x86_64) '
          'AppleWebKit/537.36 (KHTML, like Gecko) '
          'Chrome/131.0 Safari/537.36',
      extraHeaders: const {
        'Accept-Language': 'es-MX,es;q=0.8,en;q=0.6',
        'Cache-Control': 'no-cache',
        'Pragma': 'no-cache',
        'Sec-Fetch-Dest': 'empty',
        'Sec-Fetch-Mode': 'cors',
        'Sec-Fetch-Site': 'same-origin',
      },
    );
    if (aniPmStreamFromEmbedSession(direct) != null) {
      _aniPmLogger.info('AniPmIntegrated embed-session leg', {
        'leg': 'direct',
        'outcome': 'stream',
      });
      return direct;
    }
    final WebsiteJsonFetcher? fetcher = websiteJsonFetcher;
    // §950: same hidden-session leg on Android
    // (hidden WebView in Streaming), not desktop-only.
    if (fetcher == null) {
      _aniPmLogger.info('AniPmIntegrated embed-session leg', {
        'leg': 'direct',
        'outcome': 'no-stream',
      });
      return direct;
    }
    try {
      // §930: a fast transport death retries once on
      // the window the first attempt created, like
      // the §928 probes; a slow death keeps its
      // classified outcome and the window fallback.
      Future<String> fetchOnce() => fetcher(
        pageUrl: embed,
        url: api,
        headers: const {'cache-control': 'no-cache', 'pragma': 'no-cache'},
        // §915: first hidden-window creation plus a real
        // challenge pass can outlive 25 s; the budget
        // covers creation + navigation + fetch, and a
        // timeout is logged as its own outcome.
      ).timeout(const Duration(seconds: 45));
      final Stopwatch watch = Stopwatch()..start();
      String text;
      try {
        text = await fetchOnce();
      } on Object {
        if (watch.elapsed > const Duration(seconds: 10)) rethrow;
        text = await fetchOnce();
      }
      final Object? decoded = jsonDecode(text);
      _aniPmLogger.info('AniPmIntegrated embed-session leg', {
        'leg': 'hidden-web-session',
        'outcome': aniPmStreamFromEmbedSession(decoded) != null
            ? 'stream'
            : 'no-stream',
      });
      return decoded;
    } on Object catch (error) {
      // §928: classified like every hidden leg
      // (failed-timeout / failed-javascript / …),
      // never the bare `failed` that hid the cause.
      _aniPmLogger.info('AniPmIntegrated embed-session leg', {
        'leg': 'hidden-web-session',
        'outcome': hiddenSessionFailureOutcome(error),
      });
      return direct;
    }
  }

  // §924: these per-open outcome lines are info, not
  // debug — release builds log from info
  // (verboseLogLevel), so at debug they never reached
  // the exported log Okami was asked to send
  // (2026-12-22 11:11 CST log: no Integrated lines
  // at all). Bounded: one line per resolution leg.
  static final Logger _aniPmLogger = Logger('AniPmIntegrated');

  /// §916: Bilibili mirror probe outcomes (host +
  /// status only, never the signed stream URL).
  static final Logger _bilibiliLogger = Logger('BilibiliIntegrated');

  /// §911: episode-HTML integrated leg outcomes
  /// (direct vs hidden web session), no URLs.
  static final Logger _episodeHtmlLogger = Logger('EpisodeHtmlIntegrated');

  /// §898 (Okami 2026-12-21 21:14 CST, desktop Anikoto
  /// player broken on §895): an Anikoto episode
  /// resolves its megaplay embed through the site's
  /// own guest AJAX chain (watch page → episode list
  /// → server list → server) instead of loading the
  /// whole watch page, whose isolation stranded a
  /// black window with the server picker floating.
  /// Its sources are encrypted, so no honest direct
  /// stream exists for the integrated stage; the
  /// embed alone is the player. Any failure returns
  /// null and the caller falls back to the episode
  /// page, never a black stage from the resolution.
  /// §919: one in-flight chain per episode, like
  /// AniPM — stage + subtitle probe used to race
  /// duplicate AJAX chains at the same moment.
  static final Map<String, Future<String?>> _anikotoEmbedInFlight = {};

  Future<String?> _resolvedAnikotoEmbedUrl(String url) {
    if (anikotoEpisodeParts(url) == null) {
      return Future.value(null);
    }
    final String? cached = _anikotoResolved[url];
    if (cached != null) return Future.value(cached);
    return _anikotoEmbedInFlight.putIfAbsent(url, () async {
      try {
        return await _resolvedAnikotoEmbedUrlOnce(url);
      } finally {
        _anikotoEmbedInFlight.remove(url);
      }
    });
  }

  Future<String?> _resolvedAnikotoEmbedUrlOnce(String url) async {
    final parts = anikotoEpisodeParts(url);
    if (parts == null) return null;
    const Map<String, String> ajax = {'X-Requested-With': 'XMLHttpRequest'};
    final String? page = await _fetchEmbedText(url, url);
    if (page == null) return null;
    final main = anikotoWatchMainFromHtml(page);
    if (main == null) return null;
    final String episode = main.episode.isNotEmpty
        ? main.episode
        : parts.episode;
    final String? ids = anikotoEpisodeIdsFromListData(
      await _fetchEmbedJson(
        anikotoEpisodeListApiUrl(parts.host, main.animeId),
        url,
        extraHeaders: ajax,
      ),
      episode,
    );
    if (ids == null) return null;
    final Object? serverList = await _fetchEmbedJson(
      anikotoServerListApiUrl(parts.host, ids),
      url,
      extraHeaders: ajax,
    );
    // §900: the server list names which versions exist.
    final Set<String> types = anikotoServerTypesFromListData(serverList);
    final String? choiceKey = episodeLangChoiceKey(url);
    if (types.isNotEmpty && choiceKey != null) {
      _langAvailability[choiceKey] = (
        sub: types.contains('sub'),
        dub: types.contains('dub'),
      );
    }
    final String? linkId = anikotoServerLinkIdFromListData(
      serverList,
      parts.type,
    );
    if (linkId == null) return null;
    final String? embed = anikotoEmbedUrlFromServerData(
      await _fetchEmbedJson(
        anikotoServerApiUrl(parts.host, linkId),
        url,
        extraHeaders: ajax,
      ),
    );
    if (embed == null) return null;
    _anikotoResolved[url] = embed;
    return embed;
  }

  /// §895: bounded guest text GET (episode HTML for
  /// the integrated desktop stage); null on failure.
  Future<String?> _fetchEmbedText(String url, String referer) =>
      _fetchEmbedBody(
        url,
        referer: referer,
        userAgent:
            'Mozilla/5.0 (X11; Linux x86_64) '
            'AppleWebKit/537.36 (KHTML, like Gecko) '
            'Chrome/131.0 Safari/537.36',
      );

  /// §895: bounded guest JSON POST (Twitch GraphQL
  /// playback token); null on any failure.
  Future<Object?> _postEmbedJson(
    String url,
    Map<String, Object?> body,
    Map<String, String> headers,
  ) async {
    final String? text = await _fetchEmbedBody(
      url,
      extraHeaders: headers,
      postBody: body,
    );
    if (text == null) return null;
    try {
      return jsonDecode(text);
    } on Object {
      return null;
    }
  }

  /// §928 (Okami 2026-12-23 09:42 CST log PC):
  /// Haven's probe leg died in ~385 ms with outcome
  /// `failed` — a transport death (fresh hidden
  /// window opening, evaluate racing the first
  /// navigation), not a probe that ran and named
  /// nothing. A fast death is transient-shaped:
  /// retry the probe once, now on the window the
  /// first attempt created. A slow death (timeout,
  /// readiness) is not retried — it already burned
  /// its budget and the §852 window should open.
  /// Shared by AniPM/Anikoto/Hanime/Haven probes.
  Future<String> _runProbeWithFastRetry(
    WebsitePageScriptRunner runner, {
    required String pageUrl,
    required String script,
    bool waitForLoad = false,
    Duration timeout = const Duration(seconds: 45),
    // §1350: run on the standing page, no reload
    // (Hanime warm second probe).
    bool reuseStandingPage = false,
  }) async {
    final Stopwatch watch = Stopwatch()..start();
    // §1339: the named budget must reach the executor
    // (it hardcoded 40 s, so Hanime's 90 s probe died
    // at 41 s — Okami log resolveMs=41084 fallback)
    // and the caller race must cover readiness on top
    // of the script budget (class §1316).
    final Duration race = timeout + const Duration(seconds: 20);
    Future<String> run() {
      final WebsiteStandingPageScriptRunner? standing = reuseStandingPage
          ? websiteStandingPageScriptRunner
          : null;
      if (standing != null) {
        return standing(
          pageUrl: pageUrl,
          script: script,
          timeout: timeout,
        ).timeout(race);
      }
      return runner(
        pageUrl: pageUrl,
        script: script,
        waitForLoad: waitForLoad,
        timeout: timeout,
      ).timeout(race);
    }

    try {
      return await run();
    } on Object {
      if (watch.elapsed > const Duration(seconds: 10)) rethrow;
      return run();
    }
  }

  /// §895: resolve the direct stream the integrated
  /// desktop stage plays, per source guest route.
  /// Null = no honest stream; caller falls back to
  /// the §852 separate window.
  Future<({String stream, String? subtitle, String? audio})?>
  _resolveIntegratedStream(String url) async {
    final DesktopIntegratedKind? kind = desktopIntegratedKind(url);
    if (kind == null) return null;
    String? stream;
    String? subtitle;
    String? audio;
    switch (kind) {
      case DesktopIntegratedKind.youtube:
        // §988 (Okami 2026-12-24 19:14 CST PC: «Youtube
        // sigue reproduciendose por fuera»): Innertube
        // player, iOS shape first (HLS or avc1+mp4a
        // pair), Android VR muxed as second leg. Guest,
        // no API key; failure keeps the §972 wrapper
        // window. Outcome logged, never a stream URL.
        final String? videoId = youTubePlaybackVideoId(url);
        if (videoId == null) return null;
        String outcome = 'no-stream';
        for (final bool androidVr in const [false, true]) {
          final String? body = await _fetchEmbedBody(
            'https://www.youtube.com/youtubei/v1/player'
            '?prettyPrint=false',
            referer: 'https://www.youtube.com/',
            userAgent: androidVr
                ? 'com.google.android.apps.youtube.vr.oculus/'
                      '1.65.10 (Linux; U; Android 12L; Quest 3) gzip'
                : youTubeIosUserAgent,
            extraHeaders: {
              'X-YouTube-Client-Name': androidVr ? '28' : '5',
              'X-YouTube-Client-Version': androidVr ? '1.65.10' : '20.10.4',
              'Origin': 'https://www.youtube.com',
            },
            postBody: youTubePlayerRequestBody(videoId, androidVr: androidVr),
          );
          Object? data;
          try {
            data = body == null ? null : jsonDecode(body);
          } on Object {
            data = null;
          }
          final resolved = youTubeStreamFromPlayerData(data);
          if (resolved != null) {
            // §1247: probe the minted pair before mpv
            // ever sees it (§916 shape). A CDN-refused
            // iOS pair falls through to the Android VR
            // leg; both refused names no stream, so
            // the §972 wrapper window plays it at once
            // instead of a black 00:00 stage. An
            // inconclusive probe keeps the pair.
            final Map<String, String> probeHeaders = integratedStreamHeaders(
              DesktopIntegratedKind.youtube,
            );
            final List<int?> statuses = await Future.wait([
              _probeIntegratedStream(resolved.stream, probeHeaders),
              if (resolved.audio != null)
                _probeIntegratedStream(resolved.audio!, probeHeaders),
            ]);
            final int? refused = statuses
                .where(integratedStreamProbeRefused)
                .firstOrNull;
            if (refused == null) {
              stream = resolved.stream;
              audio = resolved.audio;
              subtitle = resolved.subtitle;
              outcome = androidVr ? '${resolved.outcome}-vr' : resolved.outcome;
              break;
            }
            outcome =
                '${resolved.outcome}-refused-$refused'
                '${androidVr ? '-vr' : ''}';
            continue;
          }
          outcome = data == null ? 'error' : 'unplayable';
        }
        _aniPmLogger.info('YouTubeIntegrated leg', {
          'leg': 'innertube-player',
          'outcome': outcome,
        });
      case DesktopIntegratedKind.bilibili:
        final String? api = bilibiliViewApiUrl(url);
        if (api == null) return null;
        // §896: buvid guest cookies or the view leg is
        // HTTP 412 and the stage falls back outside.
        final Object? view = await _fetchBilibiliJson(
          api,
          canonicalExternalVideoUrl(url),
        );
        final ids = bilibiliIdsFromViewData(url, view);
        if (ids == null) return null;
        final Object? play = await _fetchBilibiliJson(
          bilibiliPlayUrlApiUrl(aid: ids.aid, cid: ids.cid),
          canonicalExternalVideoUrl(url),
        );
        // §916: probe the mirror candidates and play
        // the first that answers; all-refused falls
        // back to the §852 window immediately.
        stream = await _pickBilibiliStream(bilibiliStreamsFromPlayData(play));
      case DesktopIntegratedKind.kick:
        final String? api = kickApiUrl(url);
        if (api == null) return null;
        stream = kickStreamFromData(
          url,
          await _fetchEmbedJson(api, 'https://kick.com/'),
        );
      case DesktopIntegratedKind.picarto:
        // §899: recordings resolve their own HLS from
        // the official channel-videos route; only the
        // channel page resolves the live. A popout-only
        // link (no channel) falls back to the §852
        // videopopout window, never the live popout.
        final String? videosApi = picartoChannelVideosApiUrl(url);
        if (videosApi != null) {
          stream = picartoVideoStreamFromData(
            url,
            await _fetchEmbedJson(videosApi, 'https://picarto.tv/'),
          );
          break;
        }
        if (picartoVideoParts(url) != null) return null;
        final String? api = picartoChannelDetailApiUrl(url);
        if (api == null) return null;
        stream = picartoStreamFromDetailData(
          await _fetchEmbedJson(api, 'https://picarto.tv/'),
        );
      case DesktopIntegratedKind.anipm:
        final String? embed = await _resolvedAniPmEmbedUrl(url);
        if (embed == null) {
          // §923: no embed resolved, but the episode
          // page named its HLS to the hidden probe —
          // integrated playback still lands.
          stream = _aniPmProbedStreams[url];
          break;
        }
        // §906: embed-session via the shared leg —
        // direct Dart first, hidden web session on
        // desktop when Cloudflare refuses it (the
        // §901 «por fuera y no embeded» cause).
        final Object? sessionData = await _fetchAniPmEmbedSession(embed);
        final resolved = aniPmStreamFromEmbedSession(sessionData);
        // §900: every subtitle language the session
        // offers, for the language button. §906: a
        // failed leg is not «no tracks» (§904 rule) —
        // only a real answer caches.
        final String? choiceKey = episodeLangChoiceKey(url);
        if (choiceKey != null && sessionData != null) {
          _subtitleTracks['$choiceKey:${episodeLangOf(url)}'] =
              aniPmSubtitleTracksFromEmbedSession(sessionData);
        }
        // §923: a probed page stream also covers an
        // embed-session leg that named no stream.
        stream = resolved?.stream ?? _aniPmProbedStreams[url];
        subtitle = resolved?.subtitle;
        if (stream == null) {
          // §930 (Okami 2026-12-23 10:14 CST,
          // §926+§928+§929 desktop: «Anipm aun se
          // abre por fuera», embed.settlar.io Player
          // window playing): the embed resolved and
          // its page plays in the window, yet the
          // embed-session leg named no stream for
          // the stage. Last leg, Anikoto/Hanime/
          // Haven shape: hidden session on the
          // embed page, player started muted, read
          // the HLS it requested. Outcome logged
          // classified, never a bare failed.
          final WebsitePageScriptRunner? runner = websitePageScriptRunner;
          if (runner != null) {
            try {
              final String answer = await _runProbeWithFastRetry(
                runner,
                pageUrl: embed,
                script: aniPmEmbedStreamProbeJs,
              );
              stream = aniPmStreamFromProbe(answer);
              _aniPmLogger.info('AniPmIntegrated embed leg', {
                'leg': 'hidden-embed-probe',
                'outcome': stream != null ? 'stream' : 'no-stream',
              });
            } on Object catch (error) {
              _aniPmLogger.info('AniPmIntegrated embed leg', {
                'leg': 'hidden-embed-probe',
                'outcome': hiddenSessionFailureOutcome(error),
              });
            }
          }
        }
      case DesktopIntegratedKind.anikoto:
        // §923 (Okami 2026-12-22 11:04 CST, §922
        // desktop MegaPlay window: «anikoto tampoco
        // esta embeded, usa de referencia lo que
        // hiciste con hentaila, picarto y twitch que
        // si salen embeded»): the reference sources
        // resolve deterministically in Dart — page-
        // named HLS (HentaiLa), API stream (Picarto),
        // token route (Twitch) — so Anikoto asks
        // getSources in Dart first and plays a plain
        // sources answer integrated with no hidden
        // playback at all. The `enc`-only answer
        // (§915) falls to the hidden probe, which now
        // also runs getSources in-page, scans page
        // state and starts the player muted.
        // Any failure falls back to the §852
        // solo-player window (§898), never black.
        final String? embed = await _resolvedAnikotoEmbedUrl(url);
        if (embed == null) {
          // §931: embed resolution dying was silent —
          // no AnikotoIntegrated line at all, so the
          // exported log could not tell it from a
          // probe death. Name the leg.
          _aniPmLogger.info('AnikotoIntegrated probe leg', {
            'leg': 'embed-resolve',
            'outcome': 'no-embed',
          });
          return null;
        }
        String leg = 'direct-getsources';
        String outcome = 'no-stream';
        try {
          final String? html = await _fetchEmbedText(embed, url);
          final String? dataId = html == null
              ? null
              : anikotoEmbedDataIdFromHtml(html);
          if (dataId != null) {
            for (final String api in anikotoSourcesApiUrls(embed, dataId)) {
              final Object? sources = await _fetchEmbedJson(
                api,
                embed,
                extraHeaders: const {'X-Requested-With': 'XMLHttpRequest'},
              );
              if (sources == null) continue;
              stream = anikotoStreamFromSources(sources);
              final String? choiceKey = episodeLangChoiceKey(url);
              if (choiceKey != null) {
                final List<EpisodeSubtitleTrack> tracks =
                    anikotoSubtitleTracksFromSources(sources);
                _subtitleTracks['$choiceKey:${episodeLangOf(url)}'] = tracks;
                for (final EpisodeSubtitleTrack track in tracks) {
                  if (track.isDefault) subtitle = track.url;
                }
              }
              // §931 (Okami 2026-12-23 10:21 CST,
              // §926+§928+§929 desktop: «Tambien
              // anikoto», MegaPlay window black
              // 0:00/23:40): an `enc`-only answer
              // from getSourcesNew broke the loop,
              // so the plain getSources route was
              // never asked. Only a named stream
              // ends the leg; enc falls through.
              if (stream != null) break;
            }
          }
        } on Object {
          stream = null;
        }
        if (stream != null) {
          outcome = 'stream-api';
        } else {
          leg = 'hidden-web-session';
          final WebsitePageScriptRunner? runner = websitePageScriptRunner;
          if (runner != null) {
            try {
              final String answer = await _runProbeWithFastRetry(
                runner,
                pageUrl: embed,
                script: anikotoStreamProbeJs,
              );
              stream = anikotoStreamFromProbe(answer);
              // §945: keep the probe's named reason
              // (none-dataid-enc-video0p, …) in the
              // log instead of a bare no-stream.
              outcome = stream == null
                  ? (answer.trim().startsWith('error:')
                        ? answer.trim().substring('error:'.length)
                        : 'no-stream')
                  : answer.trim().startsWith('stream-api:')
                  ? 'stream-api'
                  : 'stream';
            } on Object catch (error) {
              stream = null;
              outcome = hiddenSessionFailureOutcome(error);
            }
          }
        }
        _aniPmLogger.info('AnikotoIntegrated probe leg', {
          'leg': leg,
          'outcome': outcome,
        });
      case DesktopIntegratedKind.hanime:
        // §917: HTVPlayer names no stream to Dart (its
        // sources ride the signed handshake x-token);
        // its own player mints them in the browser, so
        // the hidden web session stands on the episode
        // page, taps the poster and the probe reads
        // the playlist the player itself requested
        // (§902 silence: it never sounds). Any failure
        // falls back to the §852 window, where the
        // session-refresh dialog now stays visible
        // instead of a dead poster (§917 isolation).
        final WebsitePageScriptRunner? runner = websitePageScriptRunner;
        if (runner == null) return null;
        String outcome = 'no-stream';
        int attempts = 0;
        try {
          // §1070 (Okami 2026-12-26 10:27 CST PC:
          // «Recuerdas que hanime ya se reproduce bien
          // y hasta integrado en android? En pc aun se
          // abre por fuera y sigue trabado en el
          // thumbnail, asi que intenta replicar lo
          // que hiciste con hanime en android pero en
          // pc»): replicate the Android leg exactly —
          // probe only after the page finished loading
          // (mobile onPageFinished gate; desktop
          // started at readyState interactive, tapping
          // a poster whose player/handshake had not
          // mounted), and when the first probe still
          // names nothing, run it once more on the
          // now-warm page (preroll already skipped/
          // closed, handshake already minted — the
          // state Android reaches after the ad, §1043)
          // instead of falling straight to the §852
          // window stuck on the thumbnail. Bounded:
          // never a third probe, references untouched.
          for (int attempt = 0; attempt < 2; attempt++) {
            attempts = attempt + 1;
            try {
              final String answer = await _runProbeWithFastRetry(
                runner,
                pageUrl: url,
                script: hanimeStreamProbeJs,
                waitForLoad: philomenaDesktopWebView,
                timeout: const Duration(seconds: 55),
                // §1350 (Okami 2026-12-31 21:03 CST
                // PC, build §1322–§1343: «sigue sin
                // reproducirse bien hanime»): attempt
                // 1 stands on the warm page attempt 0
                // earned — no reload, poster/preroll/
                // handshake state kept (§1070 for
                // real; the runner always navigated,
                // so the warm probe restarted cold).
                reuseStandingPage: attempt > 0,
              );
              stream = hanimeStreamFromProbe(answer);
              outcome = stream != null
                  ? (attempt == 0 ? 'stream' : 'stream-retry')
                  : answer.trim().replaceFirst('error:', '');
            } on Object catch (error) {
              // §1339 (Okami 2026-12-31 19:46 CST PC,
              // build §1310–§1321: «En hanime otra vez
              // el video se abrio por fuera y no
              // integrado, con el problema del boton
              // que no deja reproducir, como antes»,
              // log fallback-window resolveMs=41084):
              // the warm second probe §1070 promised
              // only ran when attempt 0 *answered*
              // no-stream — a timeout exception (the
              // executor's hardcoded 40 s, §1339
              // typedef fix) escaped the loop and the
              // §852 window opened on the dead poster.
              // A failed attempt now falls to the warm
              // retry; only attempt 1's failure is
              // final. Bounded: never a third probe.
              stream = null;
              outcome = hiddenSessionFailureOutcome(error);
            }
            if (stream != null) break;
          }
        } on Object catch (error) {
          stream = null;
          outcome = hiddenSessionFailureOutcome(error);
        }
        _aniPmLogger.info('HanimeIntegrated probe leg', {
          'leg': 'hidden-web-session',
          'outcome': outcome,
          'attempts': attempts,
        });
      case DesktopIntegratedKind.hentaiHaven:
        // §918: Haven's page names no stream (player
        // iframe + obfuscated token, §897), so the
        // §911 episodeHtml leg always fell to the
        // §852 window even after it played well. Same
        // §915/§917 transport: hidden web session on
        // the episode page, probe dismisses the ad
        // modal and reads the playlist its own player
        // requested; a cross-origin player iframe is
        // named back and the session stands on it for
        // a second probe. Failure falls back to the
        // §852 solo-player window, never black.
        final WebsitePageScriptRunner? runner = websitePageScriptRunner;
        if (runner == null) return null;
        String outcome = 'no-stream';
        try {
          String answer = await _runProbeWithFastRetry(
            runner,
            pageUrl: url,
            script: hentaiHavenStreamProbeJs,
          );
          stream = hentaiHavenStreamFromProbe(answer);
          // §922: name the leg that named the stream
          // (player-logic token route vs §918 probe)
          // and the honest no-stream outcome the
          // runner now returns instead of throwing.
          if (stream != null) {
            outcome = answer.trim().startsWith('stream-api:')
                ? 'stream-api'
                : 'stream';
          } else if (answer.trim().startsWith('error:')) {
            outcome = answer.trim().substring('error:'.length);
          }
          if (stream == null) {
            final String? frame = hentaiHavenIframeFromProbe(answer, url);
            if (frame != null) {
              answer = await _runProbeWithFastRetry(
                runner,
                pageUrl: frame,
                script: hentaiHavenStreamProbeJs,
              );
              stream = hentaiHavenStreamFromProbe(answer);
              // §924: keep the probe's own detail
              // (none-no-token/decode/api-*) instead
              // of flattening it to no-stream-iframe.
              outcome = stream != null
                  ? (answer.trim().startsWith('stream-api:')
                        ? 'stream-api-iframe'
                        : 'stream-iframe')
                  : answer.trim().startsWith('error:')
                  ? '${answer.trim().substring('error:'.length)}-iframe'
                  : 'no-stream-iframe';
            }
          }
        } on Object catch (error) {
          stream = null;
          outcome = hiddenSessionFailureOutcome(error);
        }
        _episodeHtmlLogger.info('HentaiHavenIntegrated probe leg', {
          'leg': 'hidden-web-session',
          'outcome': outcome,
        });
      case DesktopIntegratedKind.hentaiDb:
        // §1015: direct mp4 named by the page itself
        // (HAR §1009), guest only; direct Dart first,
        // hidden session retry like episodeHtml §911.
        String? html = await _fetchEmbedText(url, url);
        String leg = 'direct';
        if (html == null || hentaiDbStreamFromHtml(html, url) == null) {
          final WebsiteJsonFetcher? fetcher = websiteJsonFetcher;
          if (fetcher != null) {
            try {
              html = await fetcher(
                pageUrl: url,
                url: url,
              ).timeout(const Duration(seconds: 20));
              leg = 'hidden-web-session';
            } on Object catch (error) {
              leg = 'hidden-web-session-${hiddenSessionFailureOutcome(error)}';
            }
          }
        }
        stream = html == null ? null : hentaiDbStreamFromHtml(html, url);
        _episodeHtmlLogger.info('HentaiDbIntegrated leg', {
          'leg': leg,
          'outcome': stream != null ? 'stream' : 'no-stream',
        });
      case DesktopIntegratedKind.twitch:
        final Map<String, Object?>? body = twitchGqlBody(url);
        if (body == null) return null;
        stream = twitchStreamFromGql(
          url,
          await _postEmbedJson('https://gql.twitch.tv/gql', body, const {
            // Public web client id the site player sends.
            'Client-Id': 'kimne78kx3ncx6brgo4mv6wki5h1ko',
          }),
        );
      case DesktopIntegratedKind.vimeo:
        final String? api = vimeoConfigApiUrl(url);
        if (api == null) return null;
        stream = vimeoStreamFromConfig(
          await _fetchEmbedJson(api, 'https://vimeo.com/'),
        );
      case DesktopIntegratedKind.dailymotion:
        final String? api = dailymotionMetadataApiUrl(url);
        if (api == null) return null;
        stream = dailymotionStreamFromMetadata(
          await _fetchEmbedJson(api, 'https://www.dailymotion.com/'),
        );
      case DesktopIntegratedKind.episodeHtml:
        // §911 (Okami 2026-12-22 00:49 CST, desktop
        // §901: Hentai Haven «no estan embeded»): the
        // direct Dart fetch of the episode page is
        // Cloudflare-walled (403 challenge, verified
        // live guest), so this leg never even saw the
        // HTML and every episode fell to the §852
        // window. Same §906 transport as AniPM: retry
        // from the hidden web session standing on the
        // episode page itself (top-level navigation
        // completes the challenge, §902 silence keeps
        // it from sounding), then read the stream the
        // page names. A page naming no stream (player
        // iframe + obfuscated token) still falls back
        // to the window honestly — the leg outcome is
        // logged without URLs so a still-outside
        // desktop names its leg in the exported log.
        String? html = await _fetchEmbedText(url, url);
        String leg = 'direct';
        if (html == null || embeddedStreamFromHtml(html) == null) {
          final WebsiteJsonFetcher? fetcher = websiteJsonFetcher;
          // §950: Android hidden WebView too.
          if (fetcher != null) {
            try {
              html = await fetcher(
                pageUrl: url,
                url: url,
              ).timeout(const Duration(seconds: 20));
              leg = 'hidden-web-session';
            } on Object catch (error) {
              leg = 'hidden-web-session-${hiddenSessionFailureOutcome(error)}';
            }
          }
        }
        stream = html == null ? null : embeddedStreamFromHtml(html);
        _episodeHtmlLogger.info('EpisodeHtmlIntegrated leg', {
          'leg': leg,
          'outcome': stream != null ? 'stream' : 'no-stream',
          'host': Uri.tryParse(url)?.host ?? '',
        });
    }
    if (stream == null) return null;
    return (stream: stream, subtitle: subtitle, audio: audio);
  }

  /// §843: a Bilibili card/bookmark/template link
  /// usually names only the bvid; the official
  /// outside embed also carries aid+cid, without
  /// which many videos answer the generic playback
  /// error (BV1DqH764EoA, Okami 2026-12-21) while
  /// the watch page plays. Resolve them from the
  /// guest view API, bounded; any failure falls
  /// back to the isOutside form, never a hang.
  Future<String> _resolvedEmbedUrl(String url) async {
    final String embed = embeddedPlayerUrlFor(url);
    // §894: AniPM episode → settlar embed direct;
    // the episode page stays the fallback.
    final String? aniPm = await _resolvedAniPmEmbedUrl(url);
    if (aniPm != null) return aniPm;
    // §898: Anikoto episode → megaplay embed direct;
    // the watch page stays the fallback.
    final String? anikoto = await _resolvedAnikotoEmbedUrl(url);
    if (anikoto != null) return anikoto;
    if (!bilibiliEmbedNeedsIds(url)) return embed;
    final String? cached = _bilibiliResolved[url];
    if (cached != null) return cached;
    final String? api = bilibiliViewApiUrl(url);
    if (api == null) return embed;
    // §896: same bare-view 412 as the integrated
    // route — the buvid guest cookies ride this leg
    // too, so aid/cid actually resolve.
    final Object? view = await _fetchBilibiliJson(
      api,
      canonicalExternalVideoUrl(url),
    );
    final String? resolved = bilibiliEmbedFromViewData(url, view);
    if (resolved == null) return embed;
    _bilibiliResolved[url] = resolved;
    return resolved;
  }

  /// §833: official embed endpoints load inside an
  /// iframe under the app origin, so Twitch's `parent`
  /// matches its embedding page (a searched clip loaded
  /// top-level answered «argumentos válido» error) and
  /// YouTube keeps its referrer. Episode pages and
  /// popout pages still load top-level, where their own
  /// player/session/isolation live.
  void _load(String url) {
    final WebViewController? controller = _controller;
    if (controller == null) return;
    final int generation = ++_loadGeneration;
    unawaited(() async {
      final String embed = await _resolvedEmbedUrl(url);
      if (!mounted || generation != _loadGeneration) return;
      if (embeddedPlayerNeedsIframeWrapper(url)) {
        await controller.loadHtmlString(
          // §1097: Hanimu gets the postMessage bridge
          // wrapper, never the bare iframe.
          isHanimuPlayerUrl(url)
              ? hanimuEmbeddedIframePlayerHtml(embed)
              : embeddedIframePlayerHtml(embed),
          baseUrl: embedPlayerBaseUrl,
        );
      } else {
        await controller.loadRequest(Uri.parse(embed));
      }
    }());
  }

  _DesktopEmbedWindow? _desktopWindow;

  /// §852: join (or create) this video's native
  /// player window and open it if nobody has yet —
  /// opening a video detail on desktop plays it, like
  /// the mobile embed autoplays in the stage.
  void _acquireDesktopWindow() {
    final _DesktopEmbedWindow entry = _desktopEmbedWindows.putIfAbsent(
      _url,
      _DesktopEmbedWindow.new,
    );
    _desktopWindow = entry;
    _desktopWindowKey = _url;
    entry.refs++;
    entry.version.addListener(_onDesktopWindowChanged);
    if (!entry.open && !entry.opening && !entry.userClosed) {
      unawaited(_openDesktopWindow(entry));
    }
  }

  void _releaseDesktopWindow() {
    final _DesktopEmbedWindow? entry = _desktopWindow;
    if (entry == null) return;
    _desktopWindow = null;
    entry.version.removeListener(_onDesktopWindowChanged);
    entry.refs--;
    if (entry.refs <= 0) {
      _desktopEmbedWindows.remove(_desktopWindowKey);
      entry.isolateTimer?.cancel();
      final Webview? window = entry.webview;
      entry.webview = null;
      entry.open = false;
      if (window != null)
        unawaited(window.close().then((_) {}, onError: (Object _) {}));
    }
  }

  _DesktopIntegratedPlayer? _desktopIntegrated;

  /// §895: join (or create) this video's integrated
  /// desktop player and resolve its direct stream.
  /// Sources with no integrated route, and failed
  /// resolutions, fall back to the §852 window.
  /// §929: desktop always tries the integrated stage;
  /// mobile only for Twitch/Picarto/HentaiLa, whose
  /// desktop integrated routes Okami confirmed. Every
  /// other mobile source keeps its WebView player.
  bool get _integratedStage =>
      // §1097: Hanimu has no integrated kind by site
      // rule (official player only) — desktop takes the
      // inline stage, mobile the WebView wrapper.
      !_isHanimu &&
      (philomenaDesktopWebView || mobileNativeIntegratedUrl(_url));

  /// §929: honest fallback when the integrated route
  /// names no stream or playback dies before a frame:
  /// the §852 window on desktop (unchanged), the
  /// site-player WebView on mobile.
  void _integratedFallback() {
    if (philomenaDesktopWebView) {
      _acquireDesktopWindow();
    } else if (mounted) {
      _ensureWebViewController();
      _load(_url);
      setState(() {});
    }
  }

  void _acquireDesktopIntegrated() {
    if (desktopIntegratedKind(_url) == null) {
      _integratedFallback();
      return;
    }
    // §1078: join by work identity — a URL variant of
    // the same episode shares the sounding player
    // instead of starting a second clock.
    final String key = integratedPlayerKey(_url);
    final _DesktopIntegratedPlayer entry = _desktopIntegratedPlayers
        .putIfAbsent(key, _DesktopIntegratedPlayer.new);
    _desktopIntegrated = entry;
    _desktopIntegratedKey = key;
    entry.refs++;
    entry.version.addListener(_onDesktopWindowChanged);
    _bumpIntegratedPlayers();
    if (entry.failed) {
      _integratedFallback();
    } else if (entry.player == null && !entry.resolving) {
      unawaited(_resolveDesktopIntegrated(entry));
    }
  }

  void _releaseDesktopIntegrated() {
    final _DesktopIntegratedPlayer? entry = _desktopIntegrated;
    if (entry == null) return;
    _desktopIntegrated = null;
    entry.version.removeListener(_onDesktopWindowChanged);
    entry.refs--;
    if (entry.refs <= 0) {
      _desktopIntegratedPlayers.remove(_desktopIntegratedKey);
      entry.errorSub?.cancel();
      entry.errorSub = null;
      final VideoPlayer? player = entry.player;
      entry.player = null;
      if (player != null) unawaited(player.unload());
    }
    // §1078: a released player must not stay bound
    // in the playback bar (frozen clock after
    // leaving fullscreen).
    _bumpIntegratedPlayers();
  }

  /// §920: open-video timing (kind/host/milliseconds,
  /// never a URL or token) so the next «tarda mas»
  /// verdict can tell app-side resolution from the
  /// network/CDN in the exported log.
  static final Logger _timingLogger = Logger('VideoOpenTiming');

  Future<void> _resolveDesktopIntegrated(_DesktopIntegratedPlayer entry) async {
    entry.resolving = true;
    entry.bump();
    final Stopwatch watch = Stopwatch()..start();
    void logTiming(String outcome, {int? resolveMs, int? openMs}) {
      _timingLogger.info('VideoOpenTiming integrated', {
        'kind': desktopIntegratedKind(_url)?.name ?? 'none',
        'host': Uri.tryParse(_url)?.host ?? '',
        'outcome': outcome,
        'resolveMs': resolveMs ?? watch.elapsedMilliseconds,
        if (openMs != null) 'openMs': openMs,
      });
    }

    try {
      final resolved = await _resolveIntegratedStream(_url);
      if (resolved == null) {
        logTiming('fallback-window');
        entry.failed = true;
        // Honest fallback: the §852 separate window
        // plays what the integrated route could not.
        if (mounted && entry.refs > 0) _integratedFallback();
        return;
      }
      final VideoPlayer player = VideoPlayer();
      entry.player = player;
      // §896 (Okami 2026-12-21 20:50 CST: «y anipm no
      // reprodujo nada»): a resolved stream whose load
      // then fails (CDN refusal, dead HLS) left the
      // integrated stage black forever — entry.failed
      // only covered resolution, never playback. A
      // load error before any frame/position now marks
      // the entry failed and the §852 window plays it,
      // the same honest fallback as a failed resolve;
      // an error after real playback never yanks a
      // playing video into a window.
      entry.errorSub?.cancel();
      entry.errorSub = player.loadErrors.listen((_) {
        if (entry.failed ||
            player.rendered ||
            player.state.position > Duration.zero ||
            (player.state.playing && player.state.duration > Duration.zero)) {
          return;
        }
        // §946 (Okami 2026-12-24 04:10 CST log): Anikoto
        // resolved integrated (probe outcome=stream,
        // VideoOpenTiming integrated 5.2 s) yet the
        // MegaPlay window also played in the capture —
        // a load error before the first frame opened
        // the fallback window, then the integrated
        // player recovered and both played. Grace
        // period first; only a still-dead player falls
        // back, it is unloaded so nothing doubles, and
        // the fallback is logged like a failed resolve.
        Future<void>.delayed(const Duration(seconds: 3), () {
          if (entry.failed ||
              player.rendered ||
              player.state.position > Duration.zero ||
              (player.state.playing && player.state.duration > Duration.zero)) {
            return;
          }
          entry.failed = true;
          entry.bump();
          logTiming('fallback-window');
          if (mounted && entry.refs > 0) _integratedFallback();
          unawaited(player.unload());
        });
      });
      final int resolveMs = watch.elapsedMilliseconds;
      await player.load(
        resolved.stream,
        live: desktopIntegratedIsLive(_url),
        extraHeaders: integratedStreamHeaders(desktopIntegratedKind(_url)),
      );
      // §988: adaptive YouTube pairs its avc1 video
      // with an external mp4a track, muxed in place by
      // the app player — integrated, never a window.
      if (resolved.audio != null) {
        try {
          await player.setAudioTrack(
            AudioTrack.uri(resolved.audio!, title: 'YouTube'),
          );
        } on Object {
          // Audio track refused: video still paints and
          // the §946/§963 watchdogs judge playback.
        }
      }
      logTiming(
        'integrated',
        resolveMs: resolveMs,
        openMs: watch.elapsedMilliseconds - resolveMs,
      );
      // §900: the chosen subtitle language (or off)
      // wins over the session default.
      try {
        final String? choiceKey = episodeLangChoiceKey(_url);
        final String? choice = choiceKey == null
            ? null
            : _subtitleChoices[choiceKey];
        if (choice == '') {
          await player.setSubtitleTrack(SubtitleTrack.no());
        } else if (choice != null) {
          final List<EpisodeSubtitleTrack> tracks =
              _subtitleTracks['$choiceKey:${episodeLangOf(_url)}'] ?? const [];
          for (final EpisodeSubtitleTrack track in tracks) {
            if (track.label == choice) {
              await player.setSubtitleTrack(
                SubtitleTrack.uri(track.url, title: track.label),
              );
              break;
            }
          }
        } else if (resolved.subtitle != null) {
          await player.setSubtitleTrack(SubtitleTrack.uri(resolved.subtitle!));
        }
        // §907: this version's sync offset (0 resets a
        // delay a previous episode left on the stage).
        await player.setSubtitleDelay(_subtitleOffset);
      } on Object {
        // Subtitles are an extra; video still plays.
      }
      if (_resumeSeconds > 0) {
        try {
          await player.seek(Duration(seconds: _resumeSeconds));
        } on Object {
          // Resume is a nicety; playback still starts.
        }
      }
      if (entry.refs <= 0) {
        entry.player = null;
        await player.unload();
        return;
      }
      final bool shouldPlay = widget.embedShouldPlay?.call() ?? true;
      // §971: a fresh integrated player starts at
      // the mute state already chosen on either
      // surface (bar embed mute or global VideoBar
      // mute), never loud under an off icon.
      entry.mutedByEmbed = widget.embedMuted?.call() ?? false;
      try {
        entry.mutedByGlobal = context.read<VideoService>().muteVideos;
      } on Object {
        // No service in scope (tests): embed flag only.
      }
      entry.applyVolume();
      if (shouldPlay) await player.play();
      // §963: first-frame stall watchdog (see
      // integratedFirstFrameStalled) — a refused CDN
      // stream buffers silently, no load error ever
      // fires, and the stage stayed black 00:00.
      // One bounded wait, then the honest §852
      // window, player unloaded so nothing doubles
      // (§946), outcome named in the log.
      if (shouldPlay) {
        Timer(const Duration(seconds: 20), () {
          if (entry.failed ||
              !integratedFirstFrameStalled(
                rendered: player.rendered,
                position: player.state.position,
                duration: player.state.duration,
                // §1043: black-with-audio (Hanime
                // Android after the ad) is stalled
                // too when a surface is attached and
                // no frame ever painted — the honest
                // WebView fallback plays it instead
                // of a black stage with sound.
                surfaceAttached: player.frameSignalLive,
              )) {
            return;
          }
          entry.failed = true;
          entry.bump();
          logTiming('stalled-fallback');
          if (mounted && entry.refs > 0) _integratedFallback();
          unawaited(player.unload());
        });
      }
    } on Object {
      entry.failed = true;
      if (mounted && entry.refs > 0) _integratedFallback();
    } finally {
      entry.resolving = false;
      entry.bump();
    }
  }

  void _onDesktopWindowChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _openDesktopWindow(_DesktopEmbedWindow entry) async {
    if (entry.opening || entry.open) return;
    entry.opening = true;
    entry.userClosed = false;
    entry.error = null;
    entry.bump();
    try {
      if (!await WebviewWindow.isWebviewAvailable()) {
        throw UnsupportedError(
          'The WebView2 runtime is not installed on this '
          'computer, so the player window cannot open. '
          'Install "Microsoft Edge WebView2 Runtime" '
          'from Microsoft and try again.',
        );
      }
      final String embed = await _resolvedEmbedUrl(_url);
      final Webview window = await WebviewWindow.create(
        configuration: CreateConfiguration(
          title: desktopEmbedPlayerTitle(_url),
          windowWidth: 1280,
          windowHeight: 760,
          windows: WindowsWebviewOptions(
            userDataFolder: await philomenaDesktopWebView2UserDataFolder(),
          ),
        ),
      );
      entry.webview = window;
      window.onClose.then((_) {
        entry.isolateTimer?.cancel();
        unawaited(entry.wrapperServer?.close(force: true));
        entry.wrapperServer = null;
        if (entry.webview == window) {
          entry.webview = null;
          entry.open = false;
          // Closed by hand while a surface still shows
          // it: stage offers Play, never auto-reopens.
          entry.userClosed = entry.refs > 0;
          entry.bump();
        }
      });
      // §710/§852: ad popups never take the player
      // window; player/episode hosts navigate freely.
      // §896: an official embed launch stays on its
      // player host — its click surface must not
      // navigate the window to the watch page (login
      // modal instead of pause, Okami 2026-12-21).
      String launchUrl = desktopEmbedPlayerLaunchUrl(_url, embed);
      // §972 (Okami 2026-12-24 14:45 CST: non-Mix
      // YouTube videos answered Error 153 in the
      // desktop window): an official embed loaded
      // top-level has no embedding page/referrer, so
      // YouTube refuses it. Serve the §833 iframe
      // wrapper from loopback and launch that — the
      // embed gets a real referrer and plays solo,
      // the same wrapper mobile loads in-app.
      if (embeddedPlayerNeedsIframeWrapper(launchUrl)) {
        final HttpServer server = await HttpServer.bind(
          InternetAddress.loopbackIPv4,
          0,
        );
        entry.wrapperServer = server;
        // §1097: if Hanimu ever reaches the §852 window
        // (inline fallback), it keeps the bridge wrapper.
        final String html = isHanimuPlayerUrl(_url)
            ? hanimuEmbeddedIframePlayerHtml(launchUrl)
            : embeddedIframePlayerHtml(launchUrl);
        server.listen((HttpRequest request) {
          request.response
            ..headers.contentType = ContentType.html
            ..write(html);
          request.response.close();
        });
        launchUrl = 'http://127.0.0.1:${server.port}/';
      }
      await window.setOnUrlRequestCallback(
        (String requestUrl) => desktopEmbedNavigationAllowed(
          pageUrl: _url,
          launchUrl: launchUrl,
          requestUrl: requestUrl,
        ),
      );
      await window.launch(launchUrl);
      entry.open = true;
      // §900: resume + subtitle language in the window.
      final String resumeJs = _resumeAndSubtitleJs;
      if (resumeJs.isNotEmpty) {
        unawaited(
          window
              .evaluateJavaScript(resumeJs)
              .then((_) {}, onError: (Object _) {}),
        );
      }
      // §700: an episode page shows only its player,
      // re-applied while the site mounts it late.
      // §923: the desktop window is solo-player even
      // for AniPM — §882 keep-page is mobile-only, so
      // a failed embed resolution no longer shows
      // the whole SPA in this window.
      final String? isolate = episodePlayerIsolationJs(
        _url,
        soloPlayerWindow: true,
      );
      if (isolate != null) {
        int ticks = 0;
        entry.isolateTimer?.cancel();
        entry.isolateTimer = Timer.periodic(const Duration(seconds: 2), (
          timer,
        ) {
          ticks++;
          if (ticks > 10 || entry.webview != window) {
            timer.cancel();
            return;
          }
          unawaited(
            window
                .evaluateJavaScript(isolate)
                .then((_) {}, onError: (Object _) {}),
          );
        });
      }
    } on Object catch (e) {
      entry.error =
          'The player window could not open ($e). On '
          'Linux this usually means WebKitGTK is missing: '
          'install libwebkit2gtk-4.1-0 and try again.';
    } finally {
      entry.opening = false;
      entry.bump();
    }
  }

  /// §900: learn which versions/subtitle languages
  /// this episode really offers (AniPM bootstrap
  /// availability + settlar session tracks; Anikoto
  /// server-list types + megaplay caption tracks), so
  /// the buttons disable what does not exist instead
  /// of offering a version that silently falls back.
  Future<void> _probeEpisodeChoices() async {
    final String? key = episodeLangChoiceKey(_url);
    if (key == null) return;
    final String tracksKey = '$key:${episodeLangOf(_url)}';
    try {
      if (aniPmEpisodeParts(_url) != null) {
        final String? embed = await _resolvedAniPmEmbedUrl(_url);
        if (embed != null && !_subtitleTracks.containsKey(tracksKey)) {
          final String? api = aniPmEmbedSessionApiUrl(embed);
          if (api != null) {
            // §906: same shared embed-session leg as
            // the integrated stage — on desktop the
            // hidden web session answers where the
            // plain client gets Cloudflare 403, so
            // subtitle tracks load there too.
            final Object? session = await _fetchAniPmEmbedSession(embed);
            // §904: a failed probe is not «no tracks» —
            // only a real answer caches (an empty real
            // answer is the burned-in subhard case);
            // failure leaves the chip enabled and the
            // next surface retries.
            if (session != null) {
              _subtitleTracks[tracksKey] = aniPmSubtitleTracksFromEmbedSession(
                session,
              );
            }
          }
        }
      } else if (anikotoEpisodeParts(_url) != null) {
        final String? embed = await _resolvedAnikotoEmbedUrl(_url);
        if (embed != null && !_subtitleTracks.containsKey(tracksKey)) {
          final String? html = await _fetchEmbedText(embed, _url);
          final String? dataId = html == null
              ? null
              : anikotoEmbedDataIdFromHtml(html);
          if (dataId != null) {
            // §904: getSourcesNew demands the
            // X-Requested-With header the player JS
            // sends (403 without it, verified live
            // guest 2026-12-22 on Beastars ep. 1 sub
            // and dub); the plain getSources route is
            // the fallback. A failed probe never caches
            // as «No subtitle tracks».
            for (final String api in anikotoSourcesApiUrls(embed, dataId)) {
              final Object? sources = await _fetchEmbedJson(
                api,
                embed,
                extraHeaders: const {'X-Requested-With': 'XMLHttpRequest'},
              );
              if (sources != null) {
                _subtitleTracks[tracksKey] = anikotoSubtitleTracksFromSources(
                  sources,
                );
                break;
              }
            }
          }
        }
      }
    } on Object {
      // Buttons stay enabled; the player's own
      // effective version decides, honestly.
    }
    if (mounted) setState(() {});
  }

  Future<int> _currentPositionSeconds() async {
    // §1097: the bridge state is the position truth;
    // the wrapper page has no reachable <video>.
    if (_isHanimu) return _hanimuState?.currentTime.floor() ?? 0;
    final VideoPlayer? integrated = _desktopIntegrated?.player;
    if (integrated != null) return integrated.state.position.inSeconds;
    const String js =
        '(function(){var v=document.querySelector("video");'
        'return v ? Math.floor(v.currentTime || 0) : 0;})()';
    try {
      final WebViewController? controller = _controller;
      if (controller != null) {
        final Object result = await controller.runJavaScriptReturningResult(js);
        return int.tryParse('$result') ?? 0;
      }
      final Webview? window = _desktopWindow?.webview;
      if (window != null) {
        final Object? result = await window.evaluateJavaScript(js);
        return int.tryParse('$result') ?? 0;
      }
    } on Object {
      // Position unknown: the switch restarts.
    }
    return 0;
  }

  /// §900: a choice changed on some surface of this
  /// episode — reload this surface in the chosen
  /// version (resuming where it was), or just re-apply
  /// the subtitle language when only that changed.
  void _onChoiceChanged() {
    if (!mounted) return;
    final String next = _chosenUrl(widget.url);
    if (next == _url) {
      unawaited(_applySubtitleChoice());
      unawaited(_applySubtitleOffset());
      setState(() {});
      return;
    }
    unawaited(() async {
      _resumeSeconds = await _currentPositionSeconds();
      if (!mounted) return;
      EmbedPlayerControls.unregister(
        scope: widget.controlScope,
        url: _url,
        control: _control,
      );
      _url = next;
      _playerStalled = false;
      _register();
      if (_integratedStage) {
        _releaseDesktopIntegrated();
        _releaseDesktopWindow();
        _acquireDesktopIntegrated();
      } else {
        _ensureWebViewController();
        _load(_url);
      }
      unawaited(_probeEpisodeChoices());
      if (mounted) setState(() {});
    }());
  }

  void _chooseLang(String lang) {
    final String? key = episodeLangChoiceKey(_url);
    if (key == null || episodeLangOf(_url) == lang) return;
    _langChoices[key] = lang;
    _choiceVersion.value++;
  }

  void _chooseSubtitle(String? label) {
    final String? key = episodeLangChoiceKey(_url);
    if (key == null) return;
    if (label == null) {
      _subtitleChoices.remove(key);
    } else {
      _subtitleChoices[key] = label;
    }
    _choiceVersion.value++;
  }

  /// §907: sync offset of the version this surface
  /// plays (0 = captions as the site timed them).
  double get _subtitleOffset {
    final String? key = episodeLangChoiceKey(_url);
    if (key == null) return 0;
    return _subtitleOffsets['$key:${episodeLangOf(_url)}'] ?? 0;
  }

  void _chooseSubtitleOffset(double delta) {
    final String? key = episodeLangChoiceKey(_url);
    if (key == null) return;
    final String offsetKey = '$key:${episodeLangOf(_url)}';
    final double next = delta == 0
        ? 0
        : subtitleOffsetAfter(_subtitleOffsets[offsetKey] ?? 0, delta);
    if (next == 0) {
      _subtitleOffsets.remove(offsetKey);
    } else {
      _subtitleOffsets[offsetKey] = next;
    }
    _choiceVersion.value++;
  }

  /// §900: push the subtitle choice into whichever
  /// player this surface drives.
  Future<void> _applySubtitleChoice() async {
    final String? key = episodeLangChoiceKey(_url);
    if (key == null) return;
    final String? choice = _subtitleChoices[key];
    final VideoPlayer? integrated = _desktopIntegrated?.player;
    if (integrated != null) {
      try {
        if (choice == '') {
          await integrated.setSubtitleTrack(SubtitleTrack.no());
        } else if (choice != null) {
          final List<EpisodeSubtitleTrack> tracks =
              _subtitleTracks['$key:${episodeLangOf(_url)}'] ?? const [];
          for (final EpisodeSubtitleTrack track in tracks) {
            if (track.label == choice) {
              await integrated.setSubtitleTrack(
                SubtitleTrack.uri(track.url, title: track.label),
              );
              break;
            }
          }
        }
      } on Object {
        // Subtitles are an extra; video still plays.
      }
      return;
    }
    if (choice == null) return;
    final String js = subtitleTrackSelectionJs(choice.isEmpty ? null : choice);
    try {
      final WebViewController? controller = _controller;
      if (controller != null) {
        await controller.runJavaScript(js);
        return;
      }
      await _desktopWindow?.webview?.evaluateJavaScript(js);
    } on Object {
      // Page still loading; onPageFinished re-applies.
    }
  }

  /// §907: push the sync offset into whichever player
  /// this surface drives (native sub-delay on the
  /// integrated stage, cue shift in WebView/window).
  Future<void> _applySubtitleOffset() async {
    if (episodeLangChoiceKey(_url) == null) return;
    final double offset = _subtitleOffset;
    final VideoPlayer? integrated = _desktopIntegrated?.player;
    if (integrated != null) {
      try {
        await integrated.setSubtitleDelay(offset);
      } on Object {
        // Subtitles are an extra; video still plays.
      }
      return;
    }
    final String js = subtitleOffsetJs(offset);
    try {
      final WebViewController? controller = _controller;
      if (controller != null) {
        await controller.runJavaScript(js);
        return;
      }
      await _desktopWindow?.webview?.evaluateJavaScript(js);
    } on Object {
      // Page still loading; onPageFinished re-applies.
    }
  }

  /// §900: after a version switch loads, resume where
  /// the other version was and re-apply the subtitle
  /// language (the fresh player defaults otherwise).
  String get _resumeAndSubtitleJs {
    final String? key = episodeLangChoiceKey(_url);
    final String? choice = key == null ? null : _subtitleChoices[key];
    final StringBuffer js = StringBuffer();
    if (_resumeSeconds > 0) {
      js.write(
        '(function(){var target=$_resumeSeconds;var tries=0;'
        'var seek=function(){tries++;'
        'var v=document.querySelector("video");'
        'if(v && v.readyState>=1){try{v.currentTime=target;}catch(e){}}'
        'else if(tries<20){setTimeout(seek,500);}};seek();})();',
      );
    }
    if (choice != null) {
      js.write(subtitleTrackSelectionJs(choice.isEmpty ? null : choice));
    }
    // §907: the version's sync offset rides along —
    // a fresh player page has unshifted cues.
    final double offset = _subtitleOffset;
    if (offset != 0) js.write(subtitleOffsetJs(offset));
    return js.toString();
  }

  void _register() {
    if (_controller == null &&
        !_integratedStage &&
        !_hanimuDesktopInline &&
        _desktopWindow == null) {
      return;
    }
    EmbedPlayerControls.register(
      scope: widget.controlScope,
      url: _url,
      control: _control,
    );
  }

  void _applySessionState() {
    // §1097: ask the official player for its state;
    // ready then applies play/pause/mute (_onHanimuMessage).
    if (_isHanimu) unawaited(_hanimuCommand('hello'));
    final bool? shouldPlay = widget.embedShouldPlay?.call();
    final bool? muted = widget.embedMuted?.call();
    if (shouldPlay == false || muted == true) {
      unawaited(
        _control(
          play: shouldPlay == false ? false : null,
          muted: muted == true ? true : null,
        ),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    // §900: play the version chosen for this episode.
    _url = _chosenUrl(widget.url);
    _choiceVersion.addListener(_onChoiceChanged);
    _scheduleFillChromeHide();
    unawaited(_probeEpisodeChoices());
    if (_hanimuDesktopInline) {
      // §1097: official player inside the app stage.
      _acquireHanimuInline();
      _register();
      return;
    }
    if (_hanimuDesktopWindow) {
      _acquireDesktopWindow();
      _startHanimuPoll();
      _register();
      return;
    }
    if (_integratedStage) {
      // §895/§929: integrated stage first; the §852
      // window (desktop) or site-player WebView
      // (mobile Twitch/Picarto/HentaiLa) is only the
      // fallback.
      _acquireDesktopIntegrated();
      _register();
      return;
    }
    _ensureWebViewController();
    _load(_url);
    _register();
  }

  /// §929: create the site-player WebView once —
  /// at init for ordinary mobile sources, or as the
  /// honest fallback when a mobile native-integrated
  /// resolution fails.
  void _ensureWebViewController() {
    if (_controller != null) return;
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      // §784 (Okami 2026-12-20 01:08 CST: AniPM player
      // still «did not start»): AppInfo's agent is not
      // a browser agent at all (appName/version), and
      // §748 set exactly that — AniPM's player never
      // mounts under it. Use the real Chrome agent the
      // session capture and browse fetches send (§783).
      ..setUserAgent(
        'Mozilla/5.0 (Linux; Android 14) '
        'AppleWebKit/537.36 (KHTML, like Gecko) '
        'Chrome/131.0 Mobile Safari/537.36',
      )
      ..setBackgroundColor(Colors.black)
      // §1097: Hanimu bridge events (origin-checked in
      // the wrapper, protocol-checked again in Dart).
      ..addJavaScriptChannel(
        'FluffyHanimuPlayer',
        onMessageReceived: (message) => _onHanimuMessage(message.message),
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          // §710: popups (Stripchat on HentaiLa) never
          // take the player view; ad hosts are refused,
          // the episode/player hosts navigate freely.
          onNavigationRequest: (request) =>
              embeddedNavigationAllowed(
                pageUrl: _url,
                requestUrl: request.url,
                isMainFrame: request.isMainFrame,
              )
              ? NavigationDecision.navigate
              : NavigationDecision.prevent,
          onPageFinished: (_) {
            _applySessionState();
            _armStallProbe();
            // §1097: Hanimu is exempt from the fullscreen
            // lock — controls=0 already draws no site
            // controls and the wrapper grants the iframe
            // no fullscreen permission; nothing of ours
            // is injected over its image.
            if (_isHanimu) return;
            // §834: one fullscreen only — the app's.
            // The player's own fullscreen button is
            // hidden/neutralized in the page (official
            // embeds already get no iframe fullscreen
            // permission, §834 in video_embed.dart).
            unawaited(
              _controller
                  ?.runJavaScript(embeddedPlayerFullscreenLockJs)
                  .catchError((Object _) {}),
            );
            // §700: episode page shows only its player,
            // not the whole site around it.
            final String? isolate = episodePlayerIsolationJs(_url);
            if (isolate != null) {
              unawaited(
                _controller?.runJavaScript(isolate).catchError((Object _) {}),
              );
            }
            // §900: resume + subtitle language after a
            // version switch.
            final String resumeJs = _resumeAndSubtitleJs;
            if (resumeJs.isNotEmpty) {
              unawaited(
                _controller?.runJavaScript(resumeJs).catchError((Object _) {}),
              );
            }
          },
        ),
      );
    // §839 (Okami 2026-12-21 08:46 CST: «Sigue igual
    // anipm», episode stage black on §837): AniPM's
    // player is a cross-site iframe (embed.settlar.io)
    // whose session boot needs third-party cookies —
    // Android WebView blocks them by default (§681),
    // and this player WebView never accepted them
    // (only the sign-in captures did), so the settlar
    // session never settled and the stage stayed
    // black. Accept them here, and let media autoplay
    // without a user gesture (the isolation nudge
    // cannot reach inside a cross-origin player).
    final Object platform = _controller!.platform;
    if (platform is AndroidWebViewController) {
      unawaited(
        AndroidWebViewCookieManager(
          const PlatformWebViewCookieManagerCreationParams(),
        ).setAcceptThirdPartyCookies(platform, true).catchError((Object _) {}),
      );
      unawaited(
        platform
            .setMediaPlaybackRequiresUserGesture(false)
            .catchError((Object _) {}),
      );
    }
  }

  @override
  void didUpdateWidget(EmbeddedPagePlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      // §1097: the old Hanimu surface goes silent
      // before its URL is replaced (no ghost audio).
      _silenceHanimu();
      _hanimuState = null;
      _hanimuError = null;
      _hanimuDragSeconds = null;
      _hanimuReadyLogged = false;
    }
    if (oldWidget.url != widget.url ||
        !identical(oldWidget.controlScope, widget.controlScope)) {
      EmbedPlayerControls.unregister(
        scope: oldWidget.controlScope,
        url: _url,
        control: _control,
      );
      if (oldWidget.url != widget.url) {
        _resumeSeconds = 0;
        _url = _chosenUrl(widget.url);
      }
      _register();
    }
    if (oldWidget.url != widget.url) {
      _playerStalled = false;
      if (_hanimuDesktopInline) {
        _releaseDesktopIntegrated();
        _releaseDesktopWindow();
        _releaseHanimuInline(silence: false);
        _acquireHanimuInline();
      } else if (_hanimuDesktopWindow) {
        _releaseDesktopIntegrated();
        _releaseHanimuInline(silence: false);
        _releaseDesktopWindow();
        _acquireDesktopWindow();
        _startHanimuPoll();
      } else if (_integratedStage) {
        _releaseHanimuInline(silence: false);
        // §852/§929: playlist advance — leave the old
        // video's integrated entry/window, join/open
        // the new one's.
        _releaseDesktopIntegrated();
        _releaseDesktopWindow();
        _acquireDesktopIntegrated();
      } else {
        _releaseDesktopIntegrated();
        _releaseHanimuInline(silence: false);
        _ensureWebViewController();
        _load(_url);
      }
      unawaited(_probeEpisodeChoices());
    }
  }

  @override
  void dispose() {
    _choiceVersion.removeListener(_onChoiceChanged);
    _loadGeneration++;
    _stallTimer?.cancel();
    _fillChromeTimer?.cancel();
    // §1097: pause + mute through the bridge on the
    // way out; the inline release silences its own
    // surface before disposing it.
    if (_hanimuInlineController == null) _silenceHanimu();
    _releaseHanimuInline();
    _releaseDesktopIntegrated();
    _releaseDesktopWindow();
    final EmbedPlayerControl? underneath = EmbedPlayerControls.unregister(
      scope: widget.controlScope,
      url: _url,
      control: _control,
    );
    // §698: closing fullscreen hands the stream back to
    // the detail underneath — unless the bar paused it.
    if (underneath != null && (widget.embedShouldPlay?.call() ?? true)) {
      unawaited(underneath(play: true));
    }
    super.dispose();
  }

  /// §852: desktop stage — never the old black
  /// placeholder. It names where the video plays and
  /// offers Play/retry when the native window was
  /// closed by hand or could not open.
  Widget _desktopStage(BuildContext context) {
    // §895: integrated native stage — the video plays
    // inside the app, tap toggles play/pause, and
    // §913 gives it the shared timeline row.
    final _DesktopIntegratedPlayer? integrated = _desktopIntegrated;
    if (integrated != null && !integrated.failed) {
      final VideoPlayer? player = integrated.player;
      if (player == null) {
        return const ColoredBox(
          color: Colors.black,
          child: Center(child: HexagonalLoadingIndicator(size: 32)),
        );
      }
      // §913 (Okami 2026-12-22 00:56 CST probando
      // §901 desktop, Picarto integrado: «Los videos
      // embeded tienen un problema, no tienen linea
      // de reproducciòn»): the integrated stage was
      // the native stream with controls: null and
      // tap-to-pause only — no timeline, no times,
      // no seek (the §899 checklist even promised
      // Picarto recordings «con seek»). The shared
      // VideoBar now sits in its own row BELOW the
      // video area, inside the stage box, so detail,
      // fullscreen, playlist and media viewer all
      // get it without layout reserves changing and
      // it never overlays subtitles (§904). VODs
      // (Bilibili, HentaiLa, AniPM, Twitch VOD/clips,
      // Picarto recordings) seek; a live stream
      // shows elapsed + LIVE with no seek into the
      // fragment (§438). Mobile WebView and the
      // §852 window keep the site player's own
      // timeline, untouched. One fullscreen only
      // (§834): no fullscreen button in this bar.
      // §951: fill surfaces (flechita y pantalla
      // completa) are the Figma stage §935/§936 —
      // video large, centered and contained uncropped
      // over a blurred fill of itself, app controls
      // only: no original-player CC/gear, and no
      // duplicate VideoBar under the playback bar
      // (its timeline/transport already live there).
      // Detail keeps the §913 VideoBar row below.
      final double blurSigma = MediaQuery.sizeOf(context).shortestSide < 600
          ? 16
          : 28;
      return ColoredBox(
        color: Colors.black,
        child: Column(
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (widget.fill) ...[
                    ClipRect(
                      child: Transform.scale(
                        scale: 1.25,
                        child: ImageFiltered(
                          imageFilter: ImageFilter.blur(
                            sigmaX: blurSigma,
                            sigmaY: blurSigma,
                          ),
                          child: LeasedVideo(
                            key: const ValueKey(
                              'playback-fullscreen-blurred-fill',
                            ),
                            player: player,
                            controls: NoVideoControls,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                    ),
                    const ColoredBox(color: Color(0x59000000)),
                  ],
                  // §1057: only the frame reserves the
                  // bar height; the blurred fill above
                  // runs the whole stage behind the
                  // transparent bar (one blur, §951) —
                  // padding the whole boxed stage ended
                  // the blur above the bar and §987's
                  // copy inside it never matched.
                  Positioned.fill(
                    // §1079 (Okami 2026-12-26 11:43 CST
                    // PC): «al detectar inactividad y
                    // esconder los controles el video
                    // debe agrandarse y ocupar el
                    // espacio de la barra de tareas» —
                    // the frame reserve follows the
                    // interface: controls shown, frame
                    // above the bar (§904 subtitles);
                    // hidden by inactivity, reserve
                    // lifts and the video grows into
                    // the bar's space. Mouse move/tap
                    // reveals and the reserve returns.
                    child: ValueListenableBuilder<int>(
                      valueListenable: fullscreenMenuHiddenCount,
                      builder: (context, hidden, child) => AnimatedPadding(
                        duration: const Duration(milliseconds: 200),
                        padding: EdgeInsets.only(
                          bottom: widget.fill && hidden == 0
                              ? widget.fillBottomInset
                              : 0,
                        ),
                        child: child,
                      ),
                      child: Padding(
                        padding: EdgeInsets.zero,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            LeasedVideo(
                              key: widget.fill
                                  ? const ValueKey('playback-fullscreen-video')
                                  : null,
                              player: player,
                              controls: widget.fill ? NoVideoControls : null,
                              fit: BoxFit.contain,
                            ),
                            StreamBuilder<bool>(
                              stream: player.stream.playing,
                              builder: (context, snapshot) {
                                final bool playing =
                                    snapshot.data ?? player.state.playing;
                                return GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => unawaited(
                                    playing ? player.pause() : player.play(),
                                  ),
                                  child: playing
                                      ? const SizedBox.expand()
                                      : const Center(
                                          child: Icon(
                                            Icons.play_circle_outline,
                                            color: Colors.white70,
                                            size: 56,
                                          ),
                                        ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (!widget.fill)
              VideoBar(
                player: player,
                showFullscreen: false,
                showPlayPause: true,
                foregroundColor: Colors.white,
                safeArea: false,
              ),
          ],
        ),
      );
    }
    final _DesktopEmbedWindow? entry = _desktopWindow;
    final Widget body;
    if (entry == null || entry.opening) {
      body = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const HexagonalLoadingIndicator(size: 32),
          const SizedBox(height: 12),
          Text(
            context.tr('Opening player…'),
            style: const TextStyle(color: Colors.white70),
          ),
        ],
      );
    } else if (entry.error != null) {
      body = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.videocam_off_outlined,
            color: Colors.white54,
            size: 40,
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              entry.error!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70),
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            icon: const Icon(Icons.refresh),
            label: Text(context.tr('Retry')),
            onPressed: () => unawaited(_openDesktopWindow(entry)),
          ),
        ],
      );
    } else if (entry.open) {
      body = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.open_in_new, color: Colors.white54, size: 40),
          const SizedBox(height: 8),
          Text(
            context.tr('The video is playing in a separate window'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70),
          ),
        ],
      );
    } else {
      body = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            iconSize: 56,
            icon: const Icon(Icons.play_circle_outline, color: Colors.white70),
            tooltip: context.tr('Play'),
            onPressed: () => unawaited(_openDesktopWindow(entry)),
          ),
          Text(
            context.tr('Play'),
            style: const TextStyle(color: Colors.white70),
          ),
        ],
      );
    }
    return ColoredBox(
      color: Colors.black,
      child: Center(child: body),
    );
  }

  /// §900: Subtitled/Dubbed + subtitle-language
  /// buttons for AniPM/Anikoto episodes (Okami
  /// 2026-12-21 21:42 CST). A version the episode
  /// does not have disables once availability is
  /// known; the subtitle menu lists the languages
  /// the player really offers, plus off/default.
  Widget? _episodeChoiceControls(BuildContext context) {
    final String? key = episodeLangChoiceKey(_url);
    if (key == null) return null;
    final String lang = episodeLangOf(_url) ?? 'sub';
    final ({bool sub, bool dub})? availability = _langAvailability[key];
    final List<EpisodeSubtitleTrack>? tracks = _subtitleTracks['$key:$lang'];
    final String? subtitleChoice = _subtitleChoices[key];
    final String subtitleLabel = subtitleChoice == null
        ? context.tr('Default')
        : subtitleChoice.isEmpty
        ? context.tr('Subtitles off')
        : subtitleChoice;
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 4,
      children: [
        ChoiceChip(
          label: Text(context.tr('Subtitled')),
          selected: lang == 'sub',
          onSelected: availability != null && !availability.sub
              ? null
              : (_) => _chooseLang('sub'),
        ),
        ChoiceChip(
          label: Text(context.tr('Dubbed')),
          selected: lang == 'dub',
          onSelected: availability != null && !availability.dub
              ? null
              : (_) => _chooseLang('dub'),
        ),
        // §904 (Okami 2026-12-22 00:26 CST: «Es
        // posible que en esos botones que agregamos
        // venga un bogon desplegable con los idiomas
        // de los subtitulos?»): yes — this chip is
        // that dropdown: it lists every subtitle
        // language the episode really offers (plus
        // off/default), with a visible arrow so it
        // reads as desplegable, and opening it
        // re-probes when the tracks are not known yet
        // instead of showing an empty menu forever.
        PopupMenuButton<String>(
          tooltip: context.tr('Subtitle language'),
          enabled: tracks == null || tracks.isNotEmpty,
          onOpened: () {
            // §951: the open language menu keeps the
            // chips alive; auto-hide resumes on close.
            _fillChromeTimer?.cancel();
            if (tracks == null) unawaited(_probeEpisodeChoices());
          },
          onCanceled: _scheduleFillChromeHide,
          onSelected: (String value) => _chooseSubtitle(
            value == '__default__'
                ? null
                : value == '__off__'
                ? ''
                : value,
          ),
          itemBuilder: (context) => [
            PopupMenuItem<String>(
              value: '__default__',
              child: Text(context.tr('Default')),
            ),
            PopupMenuItem<String>(
              value: '__off__',
              child: Text(context.tr('Subtitles off')),
            ),
            for (final EpisodeSubtitleTrack track in tracks ?? const [])
              PopupMenuItem<String>(
                value: track.label,
                child: Text(track.label),
              ),
          ],
          child: Chip(
            avatar: const Icon(Icons.closed_caption_outlined, size: 18),
            label: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  tracks != null && tracks.isEmpty
                      ? context.tr('No subtitle tracks')
                      : '${context.tr('Subtitles')}: $subtitleLabel',
                ),
                if (tracks == null || tracks.isNotEmpty)
                  const Icon(Icons.arrow_drop_down, size: 18),
              ],
            ),
          ),
        ),
        // §907 (Okami 2026-12-22 00:39 CST: «Los
        // subtitulos de anikoto estan
        // desincronizados»): sub and dub share one
        // caption file timed to the sub cut, so the
        // shorter dub runs its captions late. Sync
        // adjustment per episode and version: minus
        // brings subtitles earlier, plus delays them;
        // the offset chip resets to the site timing.
        // Hidden only when the episode is known to
        // have no tracks (burned-in subtitles cannot
        // shift).
        if (tracks == null || tracks.isNotEmpty) ...[
          for (final double step in const [-5, -0.5, 0.5, 5])
            Tooltip(
              message:
                  '${context.tr('Subtitle sync')}: '
                  '${context.tr(step < 0 ? 'Subtitles earlier' : 'Subtitles later')} '
                  '(${subtitleOffsetLabel(step)})',
              child: ActionChip(
                label: Text(subtitleOffsetLabel(step)),
                onPressed: () => _chooseSubtitleOffset(step),
              ),
            ),
          if (_subtitleOffset != 0)
            Tooltip(
              message: context.tr('Reset subtitle sync'),
              child: ActionChip(
                avatar: const Icon(Icons.sync, size: 18),
                label: Text(
                  '${context.tr('Subtitle sync')}: '
                  '${subtitleOffsetLabel(_subtitleOffset)}',
                ),
                onPressed: () => _chooseSubtitleOffset(0),
              ),
            ),
        ],
      ],
    );
  }

  static String _hanimuTime(double seconds) {
    final int total = seconds.isFinite && seconds > 0 ? seconds.floor() : 0;
    final int minutes = total ~/ 60;
    final int rest = total % 60;
    return '$minutes:${rest.toString().padLeft(2, '0')}';
  }

  /// §1097: Hanimu controls in their own row BELOW
  /// the stage — play/pause, seek, time, mute, volume
  /// and quality, all through the official protocol.
  /// Nothing here ever paints over the video
  /// rectangle (site rule); an error replaces the row
  /// with an honest message and Retry, below the stage.
  Widget _hanimuControls(BuildContext context) {
    final EmbedPlayerState? state = _hanimuState;
    final String? error = _hanimuError;
    if (error != null) {
      return SizedBox(
        height: 52,
        child: Row(
          children: [
            const SizedBox(width: 12),
            const Icon(
              Icons.videocam_off_outlined,
              color: Colors.white54,
              size: 20,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(error, style: const TextStyle(color: Colors.white70)),
            ),
            TextButton.icon(
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Retry'),
              onPressed: () {
                setState(() {
                  _hanimuError = null;
                  _hanimuReadyLogged = false;
                });
                if (_hanimuDesktopInline) {
                  _releaseHanimuInline(silence: false);
                  _acquireHanimuInline();
                } else if (_hanimuDesktopWindow) {
                  _releaseDesktopWindow();
                  _acquireDesktopWindow();
                  _startHanimuPoll();
                } else {
                  _load(_url);
                }
              },
            ),
          ],
        ),
      );
    }
    final bool playing = state?.playing ?? false;
    final bool muted = state?.muted ?? false;
    final double duration = state?.duration ?? 0;
    final double position = (_hanimuDragSeconds ?? state?.currentTime ?? 0)
        .clamp(0, duration > 0 ? duration : double.infinity);
    final List<int> heights = state?.qualityHeights ?? const [];
    return SizedBox(
      height: 52,
      child: Row(
        children: [
          IconButton(
            icon: Icon(
              playing ? Icons.pause : Icons.play_arrow,
              color: Colors.white,
            ),
            tooltip: playing ? 'Pause' : 'Play',
            onPressed: () => unawaited(_control(play: !playing)),
          ),
          Expanded(
            child: Slider(
              value: duration > 0 ? position : 0,
              max: duration > 0 ? duration : 1,
              onChanged: duration > 0
                  ? (value) => setState(() => _hanimuDragSeconds = value)
                  : null,
              onChangeEnd: duration > 0
                  ? (value) {
                      setState(() => _hanimuDragSeconds = null);
                      unawaited(_control(seekToSeconds: value));
                    }
                  : null,
            ),
          ),
          Text(
            '${_hanimuTime(position)} / ${_hanimuTime(duration)}',
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
          IconButton(
            icon: Icon(
              muted || (state?.volume ?? 1) == 0
                  ? Icons.volume_off
                  : Icons.volume_up,
              color: Colors.white,
            ),
            tooltip: muted ? 'Unmute' : 'Mute',
            onPressed: () => unawaited(_control(muted: !muted)),
          ),
          SizedBox(
            width: 72,
            child: Slider(
              value: muted ? 0 : (state?.volume ?? 1).clamp(0, 1),
              onChanged: (value) => unawaited(_control(volume: value)),
            ),
          ),
          if (heights.isNotEmpty)
            PopupMenuButton<Object>(
              tooltip: 'Quality',
              icon: const Icon(Icons.high_quality, color: Colors.white),
              onSelected: (value) =>
                  unawaited(_hanimuCommand('setQuality', [value])),
              itemBuilder: (context) => [
                const PopupMenuItem<Object>(value: 'auto', child: Text('Auto')),
                for (final int height in heights)
                  PopupMenuItem<Object>(
                    value: height,
                    child: Text('${height}p'),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  /// §1097: desktop inline stage surface (wrapper
  /// page in the §1094/§1095 embedded WebView).
  Widget _hanimuInlineStage(BuildContext context) {
    final String? url = _hanimuInlineUrl;
    final InlineDesktopWebViewController? controller = _hanimuInlineController;
    if (url == null || controller == null) {
      return const ColoredBox(
        color: Colors.black,
        child: Center(child: HexagonalLoadingIndicator(size: 32)),
      );
    }
    return InlineDesktopWebView(
      key: ValueKey<String>(url),
      initialUrl: url,
      controller: controller,
      // Only the loopback wrapper and the official
      // embed host may navigate this surface.
      shouldAllowNavigation: (uri) =>
          uri.host == '127.0.0.1' ||
          uri.host == 'hanimu.tv' ||
          uri.host.endsWith('.hanimu.tv'),
      onLoadError: (_, _) {
        _hanimuLogger.info('HanimuPlayer leg', {'outcome': 'inline-error'});
        if (mounted && _hanimuError == null) {
          setState(() {
            _hanimuError = 'The Hanimu player could not start.';
          });
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final WebViewController? controller = _controller;
    // §790: key the platform view by orientation so
    // rotating recreates/resizes it at the new size
    // (same controller, no page reload) instead of
    // leaving a portrait-sized view top-left.
    final Size screen = MediaQuery.sizeOf(context);
    final bool landscape = screen.width >= screen.height;
    // §929: a mobile native-integrated surface shows
    // the integrated stage while resolving/playing;
    // only its honest fallback (entry failed) shows
    // the site-player WebView.
    final bool showIntegrated =
        _integratedStage && !(_desktopIntegrated?.failed ?? false);
    final Widget surface = _hanimuDesktopInline
        ? _hanimuInlineStage(context)
        : controller == null || showIntegrated
        ? _desktopStage(context)
        : WebViewWidget(
            // §951: in fill surfaces the platform view
            // keeps one identity across rotation —
            // recreating it on the orientation key left
            // the landscape stage black («en horizontal
            // no aparece nada», Okami 2026-12-24
            // 10:02 CST); the stage box resizes it.
            // Detail keeps the §790 orientation key.
            key: widget.fill
                ? const ValueKey<String>('embedded-fill')
                : ValueKey<bool>(landscape),
            controller: controller,
            // §904: drags belong to the player (captions
            // list, seek bar), not the detail page.
            gestureRecognizers: embeddedPlayerGestureRecognizers(),
          );
    final Widget boxed = _playerStalled && !_isHanimu
        ? Stack(
            fit: StackFit.expand,
            children: [
              surface,
              ColoredBox(
                color: Colors.black87,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.videocam_off_outlined,
                        color: Colors.white54,
                        size: 40,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'The player did not start.',
                        style: TextStyle(color: Colors.white70),
                      ),
                      const SizedBox(height: 8),
                      FilledButton.icon(
                        icon: const Icon(Icons.refresh),
                        label: const Text('Retry'),
                        onPressed: () {
                          setState(() => _playerStalled = false);
                          _controller?.reload();
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ],
          )
        : surface;
    if (widget.fill) {
      // §790: fullscreen embed is an explicitly centered
      // 16:9 stage at the current (rotated) size; black
      // bars, when the screen is wider than 16:9, split
      // evenly on both sides.
      // §834: portrait centers the same stage instead of
      // filling the tall area — a tall iframe left the
      // video stuck to the top with its controls at the
      // bottom (the player-button result in Okami's
      // captures), so both orientations now give the
      // one app-fullscreen result: centered, contained,
      // controls inside the stage.
      return LayoutBuilder(
        builder: (context, constraints) {
          if (!constraints.maxWidth.isFinite ||
              !constraints.maxHeight.isFinite) {
            return SizedBox.expand(child: boxed);
          }
          final Widget? choices = _episodeChoiceControls(context);
          // §904 (Okami 2026-12-22 00:25 CST probando
          // §901, pantalla completa Anikoto: «En
          // pantalla completa los controles se enciman
          // al video y tapan los suptitulo»): the
          // §900 choice buttons were a bottom overlay
          // ON the stage, exactly where subtitles
          // render. They now live in their own row
          // BELOW the contained stage (the stage
          // shrinks to the height left, still 16:9
          // centered, §834), so no control ever covers
          // the video or its subtitles, either
          // orientation. Without choices the stage
          // keeps the whole area, unchanged.
          // §951: flechita y pantalla completa son el
          // mismo escenario Figma §936 con UN solo fondo
          // blur general a pantalla completa (Okami
          // 2026-12-24 10:08 CST): integrated stage
          // blurs the video itself; WebView fallback
          // blurs the poster/thumbnail, never plain
          // black. Frame contained uncropped §834,
          // chips float above the bar reserve without
          // covering subtitles §904 and auto-hide; a
          // tap anywhere reveals them again.
          final double blurSigma = MediaQuery.sizeOf(context).shortestSide < 600
              ? 16
              : 28;
          // §1128 (Okami 2026-12-28 10:41 CST PC
          // Hanimu expandido: «En hanimu el reproductor
          // no muestra blur del fondo»): §1097 read the
          // site rule (nothing drawn over the image) as
          // no blur around Hanimu either, so its stage
          // sat on plain black sides. The one general
          // blur (§951) paints BEHIND/AROUND the
          // contained video rectangle, never over it:
          // the embed gives no frame, so the official
          // poster/thumbnail fills, blurred+darkened,
          // like every other WebView fallback. Title
          // above (§1101) and controls below stay
          // outside the rectangle; subtitles uncovered.
          final Widget? posterBackground =
              !showIntegrated && widget.fillBackgroundUrl.isNotEmpty
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRect(
                      child: Transform.scale(
                        scale: 1.25,
                        child: ImageFiltered(
                          imageFilter: ImageFilter.blur(
                            sigmaX: blurSigma,
                            sigmaY: blurSigma,
                          ),
                          child: widget.fillBackgroundUrl.startsWith('http')
                              ? Image.network(
                                  widget.fillBackgroundUrl,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) =>
                                      const SizedBox.shrink(),
                                )
                              : Image.file(
                                  File(widget.fillBackgroundUrl),
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) =>
                                      const SizedBox.shrink(),
                                ),
                        ),
                      ),
                    ),
                    const ColoredBox(color: Color(0x59000000)),
                  ],
                )
              : null;
          return Listener(
            onPointerDown: (_) {
              _revealFillChrome();
              widget.onFillActivity?.call();
            },
            onPointerHover: (event) {
              // §1129: real movement only (see
              // _lastFillHoverPosition).
              if (event.position == _lastFillHoverPosition) {
                return;
              }
              _lastFillHoverPosition = event.position;
              _revealFillChrome();
              widget.onFillActivity?.call();
            },
            child: ColoredBox(
              color: Colors.black,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (posterBackground != null)
                    Positioned.fill(child: posterBackground),
                  Positioned.fill(
                    // §1079: same inactivity rule for
                    // the WebView fallback stage —
                    // hidden interface, no reserve,
                    // video occupies the bar's space.
                    child: ValueListenableBuilder<int>(
                      valueListenable: fullscreenMenuHiddenCount,
                      builder: (context, hidden, child) => AnimatedPadding(
                        duration: const Duration(milliseconds: 200),
                        padding: EdgeInsets.only(
                          // §1097: Hanimu stage ends above
                          // the floating bar plus its own
                          // controls row — below the stage,
                          // never over the image.
                          // §1102 (Okami 2026-12-27 02:22
                          // CST PC: «los controles no se
                          // esconden y el video no se
                          // agranda despues de
                          // inactividad»): the reserve was
                          // unconditional, so even a hidden
                          // interface left the video small.
                          // §1079 rule now applies: hidden
                          // by inactivity, reserve lifts
                          // and the video grows into the
                          // bar + controls space; reveal
                          // brings the reserve back.
                          bottom: _isHanimu
                              ? hidden > 0
                                    ? 0
                                    : widget.fillBottomInset + 52
                              : showIntegrated || hidden > 0
                              ? 0
                              : widget.fillBottomInset,
                        ),
                        child: child,
                      ),
                      child: Padding(
                        padding: EdgeInsets.zero,
                        child: showIntegrated
                            ? boxed
                            : LayoutBuilder(
                                builder: (context, stageConstraints) {
                                  final Size box = embeddedFullscreenBoxSize(
                                    stageConstraints.biggest,
                                  );
                                  return Center(
                                    child: SizedBox(
                                      width: box.width,
                                      height: box.height,
                                      child: boxed,
                                    ),
                                  );
                                },
                              ),
                      ),
                    ),
                  ),
                  if (_isHanimu)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: widget.fillBottomInset,
                      // §1102: the controls row hides with
                      // the rest of the bottom interface
                      // on inactivity (fade + no taps),
                      // like the episode choices below;
                      // it never paints over the grown
                      // video, and reveal restores it.
                      child: ValueListenableBuilder<int>(
                        valueListenable: fullscreenMenuHiddenCount,
                        builder: (context, hidden, child) => AnimatedOpacity(
                          duration: const Duration(milliseconds: 200),
                          opacity: hidden > 0 ? 0 : 1,
                          child: IgnorePointer(
                            ignoring: hidden > 0,
                            child: child,
                          ),
                        ),
                        // §1128: no black strip of its
                        // own — the row floats over the
                        // one general blur (§951), still
                        // below the video rectangle.
                        child: _hanimuControls(context),
                      ),
                    ),
                  if (choices != null)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: widget.fillBottomInset,
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 200),
                        opacity: _fillChromeVisible ? 1 : 0,
                        child: IgnorePointer(
                          ignoring: !_fillChromeVisible,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                            child: choices,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      );
    }
    // §852 (Okami 2026-12-21 14:28 CST: «El boton de
    // open externaly aparece detras de la
    // descripción»): on desktop landscape the detail
    // caps the media box height, and stage (16:9 of a
    // wide column) + button row overflowed it, so the
    // description below painted over the button. The
    // stage now contains itself in the height left
    // after reserving the button row; unbounded
    // (mobile portrait) keeps the plain 16:9 band.
    return LayoutBuilder(
      builder: (context, constraints) {
        final Widget? choices = _episodeChoiceControls(context);
        final double buttonRowHeight =
            (choices == null ? 52 : 108) + (_isHanimu ? 52 : 0);
        Widget stage = AspectRatio(aspectRatio: 16 / 9, child: boxed);
        if (constraints.maxHeight.isFinite &&
            constraints.maxWidth.isFinite &&
            constraints.maxHeight > buttonRowHeight) {
          final Size box = embeddedFullscreenBoxSize(
            Size(constraints.maxWidth, constraints.maxHeight - buttonRowHeight),
          );
          stage = Center(
            child: SizedBox(width: box.width, height: box.height, child: boxed),
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            stage,
            // §1097: controls below the stage rectangle.
            if (_isHanimu)
              ColoredBox(color: Colors.black, child: _hanimuControls(context)),
            if (choices != null) ...[const SizedBox(height: 8), choices],
            const SizedBox(height: 8),
            TextButton.icon(
              icon: const Icon(Icons.open_in_new),
              label: Text(context.tr('Open externally')),
              onPressed: () => urls.launchUrl(
                Uri.parse(canonicalExternalVideoUrl(_url)),
                mode: urls.LaunchMode.externalApplication,
              ),
            ),
          ],
        );
      },
    );
  }
}
