import 'dart:async';
import 'dart:io';

import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_sub/flutter_sub.dart';
import 'package:rxdart/rxdart.dart';

class VideoButton extends StatelessWidget {
  const VideoButton({super.key, required this.player, this.size = 54});

  final VideoPlayer player;
  final double size;

  @override
  Widget build(BuildContext context) {
    ScaffoldFrameController? frameController = ScaffoldFrame.maybeOf(context);
    return SubStream<List<bool>>(
      create: () => CombineLatestStream.list([
        player.stream.playing.startWith(player.state.playing),
        player.stream.buffering.startWith(player.state.buffering),
        player.initialized.startWith(player.isInitialized),
      ]),
      keys: [player],
      builder: (context, states) => SubAnimationController(
        duration: defaultAnimationDuration,
        keys: [player],
        builder: (context, animationController) => AnimatedBuilder(
          animation: Listenable.merge([frameController]),
          builder: (context, child) {
            final [playing, buffering, initialized] =
                states.data ??
                [
                  player.state.playing,
                  player.state.buffering,
                  player.isInitialized,
                ];

            bool loading = !initialized || buffering;
            bool alwaysVisible = !playing || loading;
            bool shown = alwaysVisible || (frameController?.visible ?? false);
            bool showPlayButton = !playing || (playing && !loading);

            return ScaffoldFrameChild(
              shown: shown,
              child: Material(
                clipBehavior: Clip.antiAlias,
                shape: const CircleBorder(),
                color: Colors.black26,
                child: IconButton(
                  iconSize: size,
                  onPressed: () {
                    if (player.state.playing) {
                      frameController?.cancel();
                      player.pause();
                    } else {
                      player.play();
                      frameController?.hideFrame(
                        duration: const Duration(milliseconds: 500),
                      );
                    }
                  },
                  // No Center here: it expands to the
                  // loosest bounds and stretched the
                  // circular Material over the whole cover.
                  icon: SizedBox(
                    width: size,
                    height: size,
                    child: CrossFade(
                      showChild: showPlayButton,
                      duration: const Duration(milliseconds: 100),
                      secondChild: const Padding(
                        padding: EdgeInsets.all(8),
                        child: HexagonalLoadingIndicator(),
                      ),
                      child: SubValue<StreamSubscription<bool>>(
                        create: () {
                          if (player.state.playing) {
                            animationController.forward();
                          } else {
                            animationController.reverse();
                          }
                          return player.stream.playing.listen((event) {
                            if (event) {
                              animationController.forward();
                            } else {
                              animationController.reverse();
                            }
                          });
                        },
                        keys: [player, animationController],
                        dispose: (value) => value.cancel(),
                        builder: (context, _) => AnimatedBuilder(
                          animation: animationController,
                          builder: (context, child) => AnimatedIcon(
                            icon: AnimatedIcons.play_pause,
                            progress: animationController,
                            size: size,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class VideoGesture extends StatefulWidget {
  const VideoGesture({super.key, required this.forward, required this.player});

  final bool forward;
  final VideoPlayer player;

  @override
  State<VideoGesture> createState() => _VideoGestureState();
}

class _VideoGestureState extends State<VideoGesture>
    with SingleTickerProviderStateMixin {
  late AnimationController animationController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
  );
  late final Animation<double> fadeAnimation = CurvedAnimation(
    parent: animationController,
    curve: Curves.easeInOut,
  );
  int combo = 0;
  Timer? comboReset;
  @override
  void dispose() {
    comboReset?.cancel();
    animationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onDoubleTap: () async {
        Duration current = widget.player.state.position;
        Duration target = videoSeekTarget(
          position: current,
          duration: widget.player.state.duration,
          offset: widget.forward ? videoSeekStep : -videoSeekStep,
        );
        if (target == current) return;

        setState(() {
          combo++;
        });

        widget.player.seek(target);
        comboReset?.cancel();
        comboReset = Timer(
          const Duration(milliseconds: 900),
          () => setState(() => combo = 0),
        );
        await animationController.forward();
        await animationController.reverse();
      },
      child: FadeTransition(
        opacity: fadeAnimation,
        child: Stack(
          children: [
            IconMessage(
              icon: Icon(
                widget.forward ? Icons.fast_forward : Icons.fast_rewind,
                color: Colors.white,
              ),
              title: Text(
                '${videoSeekStep.inSeconds * combo} seconds',
                style: const TextStyle(color: Colors.white),
              ),
            ),
            LayoutBuilder(
              builder: (context, constraints) {
                double size = constraints.maxHeight * 2;
                return AnimatedBuilder(
                  animation: fadeAnimation,
                  builder: (context, child) => Stack(
                    alignment: Alignment.center,
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        right: widget.forward
                            ? null
                            : constraints.maxWidth * 0.2,
                        left: widget.forward
                            ? constraints.maxWidth * 0.2
                            : null,
                        child: Container(
                          width: size,
                          height: size,
                          decoration: BoxDecoration(
                            color: Theme.of(context).splashColor,
                            borderRadius: widget.forward
                                ? BorderRadius.only(
                                    topLeft: Radius.circular(size),
                                    bottomLeft: Radius.circular(size),
                                  )
                                : BorderRadius.only(
                                    topRight: Radius.circular(size),
                                    bottomRight: Radius.circular(size),
                                  ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class VideoGestures extends StatelessWidget {
  const VideoGestures({super.key, required this.player, required this.child});

  final Widget child;
  final VideoPlayer player;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => Stack(
        alignment: Alignment.center,
        children: [
          child,
          Positioned.fill(
            child: Row(
              children: [
                Expanded(child: VideoGesture(forward: false, player: player)),
                SizedBox(width: constraints.maxWidth * 0.1),
                Expanded(child: VideoGesture(forward: true, player: player)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class PostVideoRoute extends StatefulWidget {
  const PostVideoRoute({
    super.key,
    required this.child,
    required this.post,
    this.stopOnDispose = true,
  });

  final Widget child;
  final Post post;
  final bool stopOnDispose;

  static PostVideoRouteState of(BuildContext context) =>
      context.findAncestorStateOfType<PostVideoRouteState>()!;

  static PostVideoRouteState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<PostVideoRouteState>();

  @override
  State<PostVideoRoute> createState() => PostVideoRouteState();
}

class PostVideoRouteState extends State<PostVideoRoute> {
  VideoPlayer? player;
  VideoService? _videos;
  bool _wasPlaying = false;
  bool _keepPlaying = false;
  StreamSubscription<bool>? _playingSubscription;
  StreamSubscription<Duration>? _positionSubscription;
  DateTime? _lastProgressSave;
  bool _resumeTried = false;

  /// §698: panel session captured while mounted, so
  /// dispose can end an embed session without an
  /// inherited lookup on a defunct context.
  PlaylistPlayback? _playback;

  void keepPlaying() => _keepPlaying = true;

  /// §506: this player is the one the shared playback
  /// bar owns; leaving its detail (pop, swipe to the
  /// next post, another route on top) must keep it
  /// sounding in the background, never pause it here.
  bool _inPlaybackBar(VideoPlayer held) =>
      PlaylistPlayback.of(context).item != null &&
      PlaylistPlayback.of(context).playerKey == _videos?.keyOf(held);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _lease();
  }

  @override
  void didUpdateWidget(covariant PostVideoRoute oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.post != widget.post) _lease();
  }

  void _lease() {
    _playback = PlaylistPlayback.of(context);
    // §698: an embed detail (Twitch live, episode page)
    // adopts the bar session on open — its WebView is
    // the player, so there is no native playing event
    // to wait for. A session already on this embed
    // (Streaming card / fullscreen) is kept untouched
    // by registerGalleryMediaPlayback's embed guard.
    final String? file = widget.post.file;
    if (widget.stopOnDispose &&
        widget.post.type == PostType.video &&
        file != null &&
        isEmbedPlayerUrl(file)) {
      String host = '';
      try {
        host = context.read<Client>().identity.host;
      } on Object {
        host = '';
      }
      registerGalleryMediaPlayback(
        widget.post,
        playerKey: file,
        host: host,
        context: context,
      );
    }
    VideoPlayer? next = widget.post.getVideo(context);
    if (next == player) return;
    if (player case VideoPlayer previous) {
      // §506: a song/video adopted by the playback bar
      // keeps sounding in the background when this route
      // leases another post or goes offstage under a new
      // route; only the bar (or playing something else)
      // stops it.
      if (!_keepPlaying && !_inPlaybackBar(previous)) previous.pause();
      _keepPlaying = false;
      _videos?.release(previous);
    }
    player = next;
    _wasPlaying = false;
    unawaited(_playingSubscription?.cancel());
    _playingSubscription = null;
    unawaited(_positionSubscription?.cancel());
    _positionSubscription = null;
    _resumeTried = false;
    if (next != null) {
      _videos = context.read<VideoService>();
      _videos!.acquire(next);
      _hookMediaProgress(next);
      // §505/§506: Music AND video activate the shared
      // playback bar. A Gallery song/video only ever
      // played inside its detail, so the bar (Playlist
      // items only) never appeared and leaving the
      // detail stopped it. Fullscreen (stopOnDispose
      // false) does not adopt on its own: the detail
      // underneath does, and swiping fullscreen away
      // still pauses as before.
      if (widget.stopOnDispose &&
          (widget.post.type == PostType.audio ||
              widget.post.type == PostType.video)) {
        final Post post = widget.post;
        final VideoService videos = _videos!;
        String host = '';
        try {
          host = context.read<Client>().identity.host;
        } on Object {
          host = '';
        }
        void adopt(bool playing) {
          if (!playing) return;
          final String? key = videos.keyOf(next);
          if (key == null) return;
          registerGalleryMediaPlayback(
            post,
            playerKey: key,
            host: host,
            context: context,
          );
        }

        adopt(next.state.playing);
        _playingSubscription = next.stream.playing.listen(adopt);
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && player == next) _wasPlaying = next.state.playing;
      });
    }
  }

  /// §1398: progreso video/música — guardar posición
  /// (throttle 5 s + al salir) y reabrir donde iba.
  /// Solo nativo: embed/live no llegan aquí con seek
  /// fiable (getVideo los separa) y no se finge.
  String get _mediaHost {
    try {
      return context.read<Client>().identity.host;
    } on Object {
      return '';
    }
  }

  bool get _mediaTrackable =>
      widget.stopOnDispose &&
      (widget.post.type == PostType.video ||
          widget.post.type == PostType.audio) &&
      !(widget.post.file != null && isEmbedPlayerUrl(widget.post.file!));

  void _saveMediaProgress({bool force = false}) {
    final VideoPlayer? held = player;
    if (!_mediaTrackable || held == null) return;
    final DateTime now = DateTime.now();
    if (!force &&
        _lastProgressSave != null &&
        now.difference(_lastProgressSave!) < const Duration(seconds: 5)) {
      return;
    }
    _lastProgressSave = now;
    unawaited(
      MediaProgressStore.record(
        key: mediaProgressKey(_mediaHost, widget.post.id),
        host: _mediaHost,
        kind: widget.post.type == PostType.audio ? 'audio' : 'video',
        position: held.state.position,
        duration: held.state.duration,
        prohibited: postIsProhibited(host: _mediaHost, post: widget.post),
      ),
    );
  }

  void _hookMediaProgress(VideoPlayer next) {
    if (!_mediaTrackable) return;
    unawaited(_positionSubscription?.cancel());
    _positionSubscription = next.stream.position.listen((_) {
      if (next.state.playing) _saveMediaProgress();
    });
    // Resume: seek una vez cuando duración conocida y el
    // player aún está al inicio (no pisar un seek manual
    // ni una sesión de la barra ya sonando).
    unawaited(() async {
      final MediaProgressEntry? entry = await MediaProgressStore.get(
        mediaProgressKey(_mediaHost, widget.post.id),
      );
      if (!mounted || player != next || _resumeTried) return;
      _resumeTried = true;
      if (entry == null || !entry.resumable) return;
      for (int i = 0; i < 40 && mounted && player == next; i++) {
        if (next.state.duration > Duration.zero) break;
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      if (!mounted || player != next) return;
      if (next.state.position <= const Duration(seconds: 2) &&
          next.state.duration > entry.position) {
        await next.seek(entry.position);
      }
    }());
  }

  @override
  void dispose() {
    _saveMediaProgress(force: true);
    unawaited(_playingSubscription?.cancel());
    unawaited(_positionSubscription?.cancel());
    // §698: when the last embed surface for this post
    // leaves (detail popped, fullscreen minimized back
    // to a detail that is gone), the bar session ends
    // with it. While another surface remains mounted
    // (detail under fullscreen) its control is still
    // registered and the session stays. Desktop has no
    // WebView control, so only the detail route clears.
    final String? file = widget.post.file;
    final PlaylistPlayback? playback = _playback;
    if (file != null && isEmbedPlayerUrl(file) && playback != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final bool surfaceRemains = EmbedPlayerControls.hasControl(
          scope: playback,
          url: file,
        );
        if (!surfaceRemains &&
            (!philomenaDesktopWebView || widget.stopOnDispose)) {
          playback.clearEmbedIf(file);
          // §711: leaving the detail forgets a bar
          // dismissal, so reopening adopts it again.
          if (widget.stopOnDispose) {
            playback.forgetDismissedEmbed(file);
          }
        }
      });
    }
    // The lease outlives this state by a frame, so that pausing cannot land
    // on a player that has already been recycled for another video.
    if (player case VideoPlayer held) {
      // §505/§506: a song/video adopted by the playback
      // bar keeps sounding in the background while
      // navigating; the bar owns stopping. The old
      // `!held.isLeased` pause ran even for the bar's
      // player once this route released its lease, so
      // leaving the detail stopped it anyway.
      final bool inBar = _inPlaybackBar(held);
      bool stop = widget.stopOnDispose && !_wasPlaying && !inBar;
      VideoService? videos = _videos;
      // §934: leaving the detail forgets a native bar
      // dismissal too (the embed branch above only knew
      // the page URL; the native session key is the
      // stream the player holds), so reopening adopts
      // the bar again like a fresh open.
      final String? heldKey = videos?.keyOf(held);
      final PlaylistPlayback? session = _playback;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        videos?.release(held);
        if (!inBar && (stop || !held.isLeased)) held.pause();
        if (widget.stopOnDispose && heldKey != null) {
          session?.forgetDismissedEmbed(heldKey);
        }
        // §946: a rotated stream key would miss the
        // forget above; the page identity in sources
        // forgets the shared dismissal on leaving.
        if (widget.stopOnDispose) {
          for (final String source in widget.post.sources) {
            session?.forgetDismissedEmbed(source);
          }
        }
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      KeyedSubtree(key: ValueKey(widget.post.id), child: widget.child);
}

/// §551: the aspect a video must be boxed at. The player's
/// own display size wins over the post metadata: several
/// sources report a landscape/square placeholder size for a
/// vertical or square video, and boxing by metadata left it
/// letterboxed narrow instead of adapting to the width in
/// detail and fullscreen. Falls back to [fallback] (the
/// post aspect) until the player knows its real size.
double videoDisplayAspectRatio({
  required double fallback,
  int? width,
  int? height,
  int? displayWidth,
  int? displayHeight,
  double? aspect,
}) {
  if (aspect != null && aspect.isFinite && aspect > 0) return aspect;
  final int dw = displayWidth ?? 0;
  final int dh = displayHeight ?? 0;
  if (dw > 0 && dh > 0) return dw / dh;
  final int w = width ?? 0;
  final int h = height ?? 0;
  if (w > 0 && h > 0) return w / h;
  return fallback.isFinite && fallback > 0 ? fallback : 1;
}

/// §551: a video box that always adapts to the available
/// width (detail: full width, height from the real aspect;
/// fullscreen: full width unless that would overflow the
/// height, then the largest fitting size, never cropped).
/// A bare [AspectRatio] inside a [Center] could shrink to
/// the texture's intrinsic size instead.
class VideoFitWidthBox extends StatelessWidget {
  const VideoFitWidthBox({
    super.key,
    required this.aspectRatio,
    required this.child,
  });

  final double aspectRatio;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final double aspect = aspectRatio.isFinite && aspectRatio > 0
        ? aspectRatio
        : 1;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (!constraints.maxWidth.isFinite) {
          return AspectRatio(aspectRatio: aspect, child: child);
        }
        double width = constraints.maxWidth;
        double height = width / aspect;
        if (constraints.maxHeight.isFinite && height > constraints.maxHeight) {
          height = constraints.maxHeight;
          width = height * aspect;
        }
        return SizedBox(width: width, height: height, child: child);
      },
    );
  }
}

/// §1250 (Okami 2026-12-30 16:56 CST PC Picarto live:
/// «El streaming se esta reproduciendo detras de la
/// descripción y el boton de pantalla completa»): the
/// direct-live detail column (stage + live bar) gave
/// the stage unbounded height, so a wide column's
/// 16:9 stage plus the bar overflowed the detail's
/// capped media box and painted behind the
/// description below and the fullscreen actions row
/// pinned to the box bottom. Same containment the
/// embed stage got in §852: the stage fits the
/// height left after reserving the live bar, centered
/// and uncropped; unbounded height (mobile portrait
/// list) keeps the plain fit-width stage. Returns
/// null when no containment is needed/possible.
Size? directLiveDetailStageSize(
  Size available, {
  required double aspectRatio,
  double barHeight = 52,
}) {
  if (!available.width.isFinite ||
      !available.height.isFinite ||
      available.height <= barHeight) {
    return null;
  }
  return embeddedFullscreenBoxSize(
    Size(available.width, available.height - barHeight),
    aspectRatio: aspectRatio,
  );
}

class PostVideoWidget extends StatelessWidget {
  const PostVideoWidget({
    super.key,
    required this.post,
    this.fill = false,
    this.showLiveBar = false,
  });

  final Post post;

  /// §955: detail only. A direct live stream (Picarto's
  /// pre-resolved HLS) bypasses the integrated embed
  /// stage, so it never got that stage's VideoBar;
  /// fullscreen keeps the shared playback bar instead
  /// of duplicating this row.
  final bool showLiveBar;

  /// §834: true on the app fullscreen surface — an
  /// embedded player fills it (centered contained
  /// stage, no «Open externally» row under the video)
  /// instead of the detail's 16:9 band. Okami's
  /// captures 2026-12-20 22:23 CST: with the app button
  /// the embed sat in a band with «Open externally»
  /// below in portrait and cropped in landscape,
  /// because fullscreen reused the detail surface
  /// inside a square hero box.
  final bool fill;

  @override
  Widget build(BuildContext context) {
    VideoPlayer? player = post.getVideo(context);

    Widget placeholder() {
      // Expand to the aspect box: the bare image kept its
      // intrinsic thumbnail size, a small still centered in
      // a black void while the detail loaded (2026-12-09).
      return VideoFitWidthBox(
        aspectRatio: post.safeAspectRatio,
        child: PostImageWidget(
          post: post,
          size: PostImageSize.sample,
          fit: BoxFit.cover,
          showProgress: false,
          lowResCacheSize: context.watch<ImageCacheSize?>()?.size,
        ),
      );
    }

    if (post.type == PostType.audio) return PostAudioCover(post: post);
    // §685: embed/episode page plays embedded in the
    // viewer (detail and fullscreen share this widget),
    // never native "Video did not play".
    if (post.file != null && isEmbedPlayerUrl(post.file!)) {
      final PlaylistPlayback session = PlaylistPlayback.of(context);
      return EmbeddedPagePlayer(
        url: post.file!,
        fill: fill,
        // §1057: fullscreen frame reserves the bar
        // height while the one blur runs behind it.
        fillBottomInset: fill
            ? 112 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.25) +
                  MediaQuery.viewPaddingOf(context).bottom
            : 0,
        controlScope: session,
        embedShouldPlay: () =>
            session.playerKey != post.file || !session.embedPaused,
        embedMuted: () => session.playerKey == post.file && session.embedMuted,
      );
    }
    if (player == null) return placeholder();

    return SubStream<bool>(
      // §670: same shared player as the bar — rebuild on
      // playing/position too, so a failure banner can never
      // stick while the bar advances.
      create: () => CombineLatestStream.list<bool>([
        player.initialized,
        player.stream.playing.startWith(player.state.playing),
        player.stream.position
            .map((position) => position > Duration.zero)
            .startWith(player.state.position > Duration.zero),
      ]).map((values) => values.first),
      keys: [player],
      builder: (context, snapshot) {
        bool initialized = snapshot.data ?? player.isInitialized;
        if (videoFailedBannerVisible(
          failed: player.failed,
          playing: player.state.playing,
          position: player.state.position,
          duration: player.state.duration,
          rendered: player.rendered,
        )) {
          // §631: honest error + retry, never silent black.
          return Stack(
            alignment: Alignment.center,
            children: [
              placeholder(),
              SessionErrorCard(
                title: 'Video did not play',
                message:
                    'No frame or sound on this device. '
                    'Check libmpv/ffmpeg and audio output.',
                onRetry: () {
                  final String? media = player.media;
                  if (media != null) player.load(media);
                },
              ),
            ],
          );
        }
        // §648: mount the surface even before initialized,
        // placeholder over it. Gating the surface on
        // initialized deadlocked after next/back: the
        // neighbour player already had duration+params,
        // paused at 0 with no rendered frame, and the
        // frame could only render once the surface
        // mounted — black + hexagon forever.
        // §551: re-box when the player reports its real
        // size, so vertical/square videos adapt to the
        // width even when post metadata says otherwise.
        return StreamBuilder(
          stream: player.stream.videoParams,
          builder: (context, params) {
            final videoParams = params.data ?? player.state.videoParams;
            final double stageAspect = videoDisplayAspectRatio(
              fallback: post.safeAspectRatio,
              width: player.state.width,
              height: player.state.height,
              displayWidth: videoParams.dw,
              displayHeight: videoParams.dh,
              aspect: videoParams.aspect,
            );
            final Widget stage = VideoFitWidthBox(
              aspectRatio: stageAspect,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  LeasedVideo(
                    player: player,
                    // §525: videos keep sounding in the
                    // background when leaving the app, like
                    // songs (media_kit pauses video surfaces
                    // on background by default).
                  ),
                  if (!initialized) placeholder(),
                ],
              ),
            );
            // §955 (Okami 2026-12-24 10:27 CST Android,
            // capturas 1000120002/03: «a pesar de que
            // twitch y picarto son streaming, solo en
            // twitch aparece la barra infinita de
            // stream»): Twitch detail is the integrated
            // embed stage, which carries the shared
            // VideoBar below the video (§913: pause,
            // volume, elapsed, infinite live line,
            // accent LIVE badge). Picarto live is
            // pre-resolved to direct HLS (§677), so its
            // detail is this native surface and had no
            // bar at all — only the volume/fullscreen
            // overlay. Every direct live detail now
            // carries the same shared bar; no «Open
            // externally» row is added here, so the
            // integrated stage's single row (§852)
            // never duplicates.
            if (!showLiveBar || !player.isLive) return stage;
            // §1250: contain stage + bar inside the
            // detail's capped media box (see
            // directLiveDetailStageSize) so the stream
            // never paints behind the description or
            // the fullscreen button row. ClipRect keeps
            // the texture inside its stage box even
            // while the real aspect is still settling.
            return LayoutBuilder(
              builder: (context, constraints) {
                final Size? box = directLiveDetailStageSize(
                  constraints.biggest,
                  aspectRatio: stageAspect,
                );
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (box == null)
                      ClipRect(child: stage)
                    else
                      Center(
                        child: SizedBox(
                          width: box.width,
                          height: box.height,
                          child: ClipRect(child: stage),
                        ),
                      ),
                    ColoredBox(
                      color: Colors.black,
                      child: VideoBar(
                        player: player,
                        showFullscreen: false,
                        showPlayPause: true,
                        foregroundColor: Colors.white,
                        safeArea: false,
                      ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }
}

/// A still thumbnail for a video post whose preview itself is a
/// video file: Derpibooru serves every representation of a video,
/// including the thumbnails, as `.webm`, so the image widget cannot
/// decode it and the grid tile stays black. A paused player shows
/// the video's first frame instead — the same still the website
/// shows — using the small thumbnail file, not the full video.
/// Only used when the preview URL is a video file; posts with a
/// static preview (like e621's) keep the image path.
class PostVideoThumbnail extends StatelessWidget {
  const PostVideoThumbnail({super.key, required this.post, this.fit});

  final Post post;
  final BoxFit? fit;

  @override
  Widget build(BuildContext context) {
    final String? url = post.preview;
    if (url == null) return const SizedBox.shrink();
    final VideoPlayer player = context.watch<VideoService>().getVideo(url);

    return SubStream<bool>(
      create: () => player.initialized,
      keys: [player],
      builder: (context, snapshot) {
        final bool initialized = snapshot.data ?? player.isInitialized;
        // §648: surface mounts under the still (same
        // initialized deadlock as the detail surface).
        return AspectRatio(
          aspectRatio: post.safeAspectRatio,
          child: Stack(
            fit: StackFit.expand,
            children: [
              LeasedVideo(
                player: player,
                // §525: videos keep sounding in the
                // background when leaving the app, like
                // songs (media_kit pauses video surfaces
                // on background by default).
              ),
              if (!initialized)
                PostImageWidget(
                  post: post,
                  size: PostImageSize.preview,
                  fit: fit ?? BoxFit.cover,
                  showProgress: false,
                  withLowRes: false,
                ),
            ],
          ),
        );
      },
    );
  }
}

bool _isImageLikeUrl(String? url) {
  if (url == null || url.isEmpty) return false;
  final String path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
  // Extensionless/signed thumbnail URLs are images until
  // proven otherwise; only known media files are rejected
  // (SoFurry song thumbnails showed the source icon).
  return !const {
    '.mp3',
    '.ogg',
    '.wav',
    '.flac',
    '.m4a',
    '.aac',
    '.mp4',
    '.webm',
    '.mov',
    '.mkv',
    '.avi',
  }.any(path.endsWith);
}

/// The visual of an audio/reading post, like the video
/// still: cover/thumbnail, then author profile image, then
/// source icon, then the kind icon. A failed cover advances
/// down the chain instead of showing a broken image.
class PostAudioCover extends StatelessWidget {
  const PostAudioCover({
    super.key,
    required this.post,
    this.fit,
    this.fallbackIcon = Icons.music_note,
  });

  final Post post;
  final BoxFit? fit;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    // §1440: detail/fullscreen top follows the live radio
    // session cover (song art, else source icon) like the
    // bar, instead of the snapshot preview the synthetic
    // post was opened with.
    return ListenableBuilder(
      listenable: PlaylistPlayback.of(context),
      builder: (context, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    final String? liveCover = liveRadioCoverUrl(
      PlaylistPlayback.of(context),
      post,
    );
    final String? sourceHost = post.sources.isEmpty
        ? null
        : Uri.tryParse(post.sources.first)?.host;
    final List<String> covers = [
      if (liveCover != null && liveCover.isNotEmpty) liveCover,
      if (_isImageLikeUrl(post.preview) && post.preview != liveCover)
        post.preview!,
      if (_isImageLikeUrl(post.sample) && post.sample != post.preview)
        post.sample!,
      if (authorAvatarFor(host: sourceHost, username: post.uploaderName)
          case final String avatar)
        if (avatar != post.preview && avatar != post.sample) avatar,
      if (soFurryAvatarForHandle(post.uploaderName) case final String avatar)
        if (avatar != post.preview && avatar != post.sample) avatar,
      if (tailspaceAvatarForArtist(post.uploaderName) case final String avatar)
        if (avatar != post.preview && avatar != post.sample) avatar,
    ];
    Widget fallback() => ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Center(
        child: post.sources.isNotEmpty
            ? SiteFavicon(url: post.sources.first, size: 96)
            : Icon(fallbackIcon, size: 96, color: dimTextColor(context)),
      ),
    );
    Widget coverAt(int index, double width, double height) {
      if (index >= covers.length) return fallback();
      final File? local = postImageLocalFile(covers[index]);
      if (local != null) {
        return Image.file(
          local,
          fit: fit ?? BoxFit.cover,
          width: width,
          height: height,
          errorBuilder: (_, _, _) => coverAt(index + 1, width, height),
        );
      }
      return Image.network(
        covers[index],
        fit: fit ?? BoxFit.cover,
        // Finite display size always: width/height
        // infinity under the detail list's unbounded
        // height made ImageSizeInfo compute Infinity/NaN
        // bytes (log evidence 2026-12-09, ~690 errors).
        width: width,
        height: height,
        headers: mediaHttpHeaders(covers[index]),
        errorBuilder: (_, _, _) => coverAt(index + 1, width, height),
      );
    }

    // A surface behind a contained cover: never a black
    // void around a thumbnail/avatar (2026-12-09).
    return LayoutBuilder(
      builder: (context, constraints) {
        final double width = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : 400;
        final double height = constraints.hasBoundedHeight
            ? constraints.maxHeight
            : width;
        return SizedBox(
          width: width,
          height: height,
          child: ColoredBox(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: coverAt(0, width, height),
          ),
        );
      },
    );
  }
}

/// An audio player with the video viewer's controls: cover
/// (thumbnail, else [fallback] — source icon for feeds, app
/// icon for imported audio), play button and playback bar.
class MediaAudioPlayer extends StatelessWidget {
  const MediaAudioPlayer({
    super.key,
    required this.url,
    this.cover,
    this.fallback,
    this.showBar = true,
  });

  /// §603: false in fullscreen, where the shared
  /// playback-bar design is the bottom overlay instead
  /// of this player's own seek row.
  final bool showBar;

  final String url;

  /// Cover image widget (thumbnail/avatar), when there is one.
  final Widget? cover;

  /// Shown when there is no cover.
  final Widget? fallback;

  @override
  Widget build(BuildContext context) {
    final VideoPlayer player = context.watch<VideoService>().getVideo(url);
    // Reserve room for the playback bar whenever the height
    // is bounded (landscape detail, fullscreen's square hero
    // box): a width-sized square cover pushed the bar below
    // the visible area, so no player showed (SoFurry phone
    // evidence 2026-12-09). In an unbounded list the cover
    // keeps the full width as before.
    return LayoutBuilder(
      builder: (context, constraints) {
        final double width = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : 400;
        final double barReserve = showBar ? 72 : 0;
        final double coverSize = constraints.hasBoundedHeight
            ? (constraints.maxHeight - barReserve).clamp(0.0, width)
            : width;
        return SizedBox(
          width: width,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: SizedBox(
                  width: coverSize,
                  height: coverSize,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () =>
                        player.state.playing ? player.pause() : player.play(),
                    child: Stack(
                      alignment: Alignment.center,
                      fit: StackFit.expand,
                      children: [
                        cover ??
                            ColoredBox(
                              color: Theme.of(
                                context,
                              ).colorScheme.surfaceContainerHighest,
                              child: Center(
                                child:
                                    fallback ??
                                    Icon(
                                      Icons.music_note,
                                      size: 96,
                                      color: dimTextColor(context),
                                    ),
                              ),
                            ),
                        // Centered at natural size: as a direct
                        // StackFit.expand child the button's circular
                        // Material filled the whole cover (giant
                        // black circle, phone evidence 2026-12-09).
                        Center(child: VideoButton(player: player)),
                      ],
                    ),
                  ),
                ),
              ),
              // §987: seek row clear of the cover above
              // it (barReserve 72 already budgets the
              // bar plus this gap).
              if (showBar) ...[
                const SizedBox(height: 8),
                VideoBar(player: player, showFullscreen: false),
              ],
            ],
          ),
        );
      },
    );
  }
}
