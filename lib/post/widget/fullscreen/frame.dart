import 'dart:ui' show ImageFilter;

import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/task/task.dart';
import 'package:flutter/material.dart';
import 'package:flutter_sub/flutter_sub.dart';

class PostFullscreenFrame extends StatelessWidget {
  const PostFullscreenFrame({
    super.key,
    required this.child,
    required this.post,
    this.drawer,
    this.endDrawer,
    this.floatingActionButton,
  });

  final Post post;
  final Widget child;
  final Widget? drawer;
  final Widget? endDrawer;
  final Widget? floatingActionButton;

  @override
  Widget build(BuildContext context) {
    ThemeData theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        appBarTheme: theme.appBarTheme.copyWith(
          systemOverlayStyle: theme.appBarTheme.systemOverlayStyle!.copyWith(
            statusBarIconBrightness: Brightness.light,
            statusBarColor: Colors.black26,
          ),
        ),
      ),
      child: ScaffoldFrame(
        controller: ScaffoldFrame.maybeOf(context),
        child: _SuppressBubbleWhileFrameHidden(
          child: ScaffoldFrameSystemUI(
            child: Builder(
              builder: (context) {
                VideoPlayer? player = post.getVideo(context);
                // §603: fullscreen song/video adopts the
                // shared playback bar (same player, no
                // restart, no second player) and that
                // bar design is the bottom overlay —
                // title marquee, full-width controls at
                // middle height, progress/volume. The
                // old plain VideoBar row is gone.
                if (player != null &&
                    (post.type == PostType.audio ||
                        post.type == PostType.video)) {
                  final VideoService videos = context.read<VideoService>();
                  final String? key = videos.keyOf(player);
                  if (key != null &&
                      (PlaylistPlayback.of(context).item == null ||
                          PlaylistPlayback.of(context).playerKey == key)) {
                    String host = '';
                    try {
                      host = context.read<Client>().identity.host;
                    } on Object {
                      host = '';
                    }
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      registerGalleryMediaPlayback(
                        post,
                        playerKey: key,
                        host: host,
                        context: context,
                      );
                    });
                  }
                } else if (post.type == PostType.video &&
                    post.file != null &&
                    isEmbedPlayerUrl(post.file!)) {
                  // §698: fullscreen embed adopts the same
                  // bar session as its detail (guard keeps
                  // an existing session untouched); opened
                  // straight from a tile it starts one.
                  String host = '';
                  try {
                    host = context.read<Client>().identity.host;
                  } on Object {
                    host = '';
                  }
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    registerGalleryMediaPlayback(
                      post,
                      playerKey: post.file!,
                      host: host,
                      context: context,
                    );
                  });
                }
                return PlaybackExpandedMarker(
                  // §1079: video/audio fullscreen carries
                  // the Figma title bar in its app bar
                  // (title/author top, close X beside
                  // options), so the bar below paints
                  // no duplicate chevron/X in its
                  // controls row.
                  carriesTitleBar:
                      post.type == PostType.video ||
                      post.type == PostType.audio,
                  // §912: mouse move / wheel reveal the
                  // frame (app-bar back + playback bar
                  // minimize) and Esc exits this page's
                  // own navigator — desktop fullscreen
                  // had neither (HentaiLa integrado,
                  // Okami 2026-12-22 00:52 CST). Tap
                  // pause/toggle below is untouched.
                  child: FullscreenExitScope(
                    onReveal: () {
                      final ScaffoldFrameController controller =
                          ScaffoldFrame.of(context);
                      controller.showFrame();
                      if (player?.state.playing ?? true) {
                        controller.hideFrame(
                          duration: const Duration(seconds: 3),
                        );
                      }
                    },
                    child: AdaptiveScaffold(
                      backgroundColor: Colors.transparent,
                      extendBodyBehindAppBar: true,
                      extendBody: true,
                      appBar: ScaffoldFrameAppBar(
                        child: PostFullscreenAppBar(post: post),
                      ),
                      drawer: drawer,
                      endDrawer: endDrawer,
                      // §603: no bottom VideoBar — the shared
                      // playback bar overlays fullscreen.
                      bottomNavigationBar: null,
                      body: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        // §626: drag up/down on the media
                        // minimizes (video already dismisses
                        // via DragToDismiss); controls and
                        // progress overlay above, so their
                        // taps/drags never reach this.
                        onVerticalDragEnd: (details) {
                          if (player != null && post.type == PostType.video) {
                            return;
                          }
                          if ((details.primaryVelocity ?? 0).abs() > 300) {
                            Navigator.of(context).maybePop();
                          }
                        },
                        onTap: () {
                          ScaffoldFrameController controller = ScaffoldFrame.of(
                            context,
                          );
                          // §626: tap on song/video pauses,
                          // tap again resumes, always showing
                          // the controls/state; §603 auto-hide
                          // only while playing. Images keep
                          // the plain frame toggle.
                          if (player != null &&
                              (post.type == PostType.audio ||
                                  post.type == PostType.video)) {
                            final bool playing = player.state.playing;
                            if (playing) {
                              player.pause();
                            } else {
                              player.play();
                            }
                            if (!controller.visible) {
                              controller.toggleFrame();
                            }
                            if (!playing) {
                              controller.hideFrame(
                                duration: const Duration(seconds: 2),
                              );
                            }
                            return;
                          }
                          controller.toggleFrame();
                          if ((player?.state.playing ?? false) &&
                              controller.visible) {
                            controller.hideFrame(
                              duration: const Duration(seconds: 2),
                            );
                          }
                        },
                        child: Stack(
                          fit: StackFit.passthrough,
                          alignment: Alignment.center,
                          children: [
                            Positioned.fill(
                              child: DismissFade(
                                // §1079: one general blur
                                // (§951) behind title, frame
                                // and the transparent bar —
                                // the scaffold color here was
                                // the separate dark band under
                                // the video in Okami's capture
                                // whenever the stage blur did
                                // not run behind the bar.
                                // Playback fullscreen blurs
                                // the post preview; images
                                // keep the scaffold ground.
                                child: ListenableBuilder(
                                  listenable: PlaylistPlayback.of(context),
                                  builder: (context, _) {
                                    // §1440: fullscreen blur follows
                                    // the live radio cover like the
                                    // bar/detail top, not the
                                    // snapshot preview.
                                    final String? blurCover =
                                        liveRadioCoverUrl(
                                          PlaylistPlayback.of(context),
                                          post,
                                        ) ??
                                        post.preview ??
                                        post.sample;
                                    return (post.type == PostType.video ||
                                                post.type == PostType.audio) &&
                                            blurCover != null
                                        ? Stack(
                                            fit: StackFit.expand,
                                            children: [
                                              ClipRect(
                                                child: Transform.scale(
                                                  scale: 1.25,
                                                  child: ImageFiltered(
                                                    imageFilter:
                                                        ImageFilter.blur(
                                                          sigmaX: 28,
                                                          sigmaY: 28,
                                                        ),
                                                    child: Image.network(
                                                      blurCover,
                                                      fit: BoxFit.cover,
                                                      errorBuilder: (_, _, _) =>
                                                          ColoredBox(
                                                            color: Theme.of(
                                                              context,
                                                            ).scaffoldBackgroundColor,
                                                          ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              const ColoredBox(
                                                color: Color(0x59000000),
                                              ),
                                            ],
                                          )
                                        : ColoredBox(
                                            color: Theme.of(
                                              context,
                                            ).scaffoldBackgroundColor,
                                          );
                                  },
                                ),
                              ),
                            ),
                            if (player != null && post.type != PostType.audio)
                              DragToDismiss(
                                child: Stack(
                                  fit: StackFit.passthrough,
                                  alignment: Alignment.center,
                                  children: [
                                    child,
                                    DismissFade(
                                      child: VideoButton(player: player),
                                    ),
                                  ],
                                ),
                              )
                            else
                              child,
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _SuppressBubbleWhileFrameHidden extends StatefulWidget {
  const _SuppressBubbleWhileFrameHidden({required this.child});

  final Widget child;

  @override
  State<_SuppressBubbleWhileFrameHidden> createState() =>
      _SuppressBubbleWhileFrameHiddenState();
}

class _SuppressBubbleWhileFrameHiddenState
    extends State<_SuppressBubbleWhileFrameHidden> {
  TasksController? _tasks;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tasks = context.read<TasksController?>();
  }

  @override
  void dispose() {
    final TasksController? tasks = _tasks;
    if (tasks != null && tasks.suppressBubble.value) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => tasks.suppressBubble.value = false,
      );
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ScaffoldFrameController frame = ScaffoldFrame.of(context);
    return SubListener(
      listenable: frame,
      listener: () {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _tasks?.suppressBubble.value = !frame.visible;
        });
      },
      builder: (context) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _tasks?.suppressBubble.value = !frame.visible;
        });
        return widget.child;
      },
    );
  }
}
