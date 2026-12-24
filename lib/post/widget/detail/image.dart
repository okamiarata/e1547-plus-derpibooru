import 'package:e1547/app/app.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/widget/pdf_viewer.dart';
import 'package:flutter/material.dart';

class PostDetailImage extends StatelessWidget {
  const PostDetailImage({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    return PostImageWidget(
      post: post,
      size: postDetailImageSize(post),
      fit: BoxFit.contain,
      lowResCacheSize: context.watch<ImageCacheSize?>()?.size,
    );
  }
}

class PostDetailVideo extends StatelessWidget {
  const PostDetailVideo({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    VideoPlayer? player = post.getVideo(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: player != null
          ? () => player.state.playing ? player.pause() : player.play()
          : null,
      child: Stack(
        alignment: Alignment.center,
        fit: StackFit.passthrough,
        children: [
          PostVideoWidget(post: post, showLiveBar: true),
          if (player != null)
            Positioned.fill(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 16,
                    horizontal: 8,
                  ),
                  child: VideoButton(player: player),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class PostDetailImageActions extends StatelessWidget {
  const PostDetailImageActions({
    super.key,
    required this.post,
    required this.child,
    this.onOpen,
  });

  final Post post;
  final Widget child;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final filter = context.watch<PostFilter?>();
    final denied = filter?.denies(post) ?? false;

    VoidCallback? onTap;

    bool visible = post.file != null && (!denied || post.isFavorited);

    if (visible) {
      onTap = post.type == PostType.unsupported
          ? () => isPdfUrl(post.file!)
                ? openPdfViewer(
                    context,
                    url: post.file,
                    title: 'PDF',
                    headers: mediaHttpHeaders(post.file!),
                  )
                : launch(post.file!)
          : onOpen;
    }

    Widget playOverlay() {
      VideoPlayer? player = post.getVideo(context);
      return InkWell(
        hoverColor: Colors.transparent,
        onTap: player != null
            ? () => player.state.playing ? player.pause() : player.play()
            : onTap,
        child: child,
      );
    }

    Widget muteButton() {
      return CrossFade.builder(
        // Audio's own player bar already carries the volume
        // control; this outer mute duplicated it. §955:
        // a direct live detail carries the shared
        // VideoBar (volume included), so the outer mute
        // hides there too instead of duplicating it.
        showChild:
            post.type == PostType.video &&
            post.file != null &&
            !(post.getVideo(context)?.isLive ?? false),
        builder: (context) => const Card(
          elevation: 0,
          color: Colors.black12,
          child: VideoServiceVolumeControl(),
        ),
      );
    }

    Widget? openButton() {
      if (post.type != PostType.unsupported) return null;
      return Card(
        elevation: 0,
        color: Colors.black12,
        child: InkWell(
          onTap: onTap,
          child: Row(
            children: [
              Padding(
                padding: EdgeInsets.symmetric(vertical: 2),
                child: Icon(Icons.open_in_new, size: 16),
              ),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 5),
                child: Text(context.tr('Open')),
              ),
            ],
          ),
        ),
      );
    }

    Widget? fullscreenButton() {
      if ((post.type != PostType.video && post.type != PostType.audio) ||
          onTap == null) {
        return null;
      }
      return CrossFade.builder(
        showChild: visible,
        builder: (context) => Card(
          elevation: 0,
          color: Colors.black12,
          child: InkWell(
            onTap: onTap,
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(Icons.fullscreen, size: 24, color: Colors.white),
            ),
          ),
        ),
      );
    }

    Widget? showButton() {
      if (filter == null || !filter.blocks(post)) return null;
      return Card(
        color: denied ? Colors.transparent : Colors.black12,
        elevation: 0,
        child: InkWell(
          onTap: () =>
              denied ? filter.allow(post.id) : filter.disallow(post.id),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Icon(
                    denied ? Icons.visibility : Icons.visibility_off,
                    size: 16,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Text(denied ? 'show' : 'hide'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Stack(
      fit: StackFit.passthrough,
      children: [
        playOverlay(),
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: Padding(
            // §955: above the direct-live VideoBar row,
            // so fullscreen never covers the LIVE badge.
            padding: EdgeInsets.fromLTRB(
              4,
              0,
              4,
              post.type == PostType.video &&
                      (post.getVideo(context)?.isLive ?? false)
                  ? 52
                  : 0,
            ),
            child: Row(
              children: [
                muteButton(),
                const Spacer(),
                ?openButton(),
                ?fullscreenButton(),
                ?showButton(),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class PostDetailImageDisplay extends StatelessWidget {
  const PostDetailImageDisplay({super.key, required this.post, this.onTap});

  final Post post;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    if (post is Ghost) {
      return AspectRatio(
        aspectRatio: post.safeAspectRatio,
        child: const Bone(
          width: double.infinity,
          height: double.infinity,
          borderRadius: BorderRadius.zero,
        ),
      );
    }
    return PostDetailImageActions(
      onOpen: onTap,
      post: post,
      child: PostImageOverlay(
        post: post,
        builder: (context) => Center(
          child: ContentHero(
            tag: post.link,
            content: FittedContent(
              fit: BoxFit.contain,
              aspectRatio: post.safeAspectRatio,
            ),
            child: ImageCacheSizeProvider(
              size: context.watch<ImageCacheSize?>()?.size,
              // Reading/music/web covers get their own square
              // box: under the detail list's unbounded height
              // an infinity-sized cover collapsed to a lone
              // icon/play sign at the top-left on black
              // (SoFurry phone evidence 2026-12-09). Music
              // gets the complete audio player (cover, play,
              // playback bar), not a loose play sign.
              child: post.ext == 'txt'
                  ? AspectRatio(
                      aspectRatio: 1,
                      child: PostAudioCover(
                        post: post,
                        fit: BoxFit.contain,
                        fallbackIcon: Icons.menu_book,
                      ),
                    )
                  : switch (post.type) {
                      PostType.audio =>
                        post.file == null
                            ? AspectRatio(
                                aspectRatio: 1,
                                child: PostAudioCover(
                                  post: post,
                                  fit: BoxFit.contain,
                                ),
                              )
                            : MediaAudioPlayer(
                                url: post.file!,
                                cover: PostAudioCover(
                                  post: post,
                                  fit: BoxFit.contain,
                                ),
                              ),
                      PostType.video => PostDetailVideo(post: post),
                      PostType.unsupported => AspectRatio(
                        aspectRatio: 1,
                        child: PostAudioCover(
                          post: post,
                          fit: BoxFit.contain,
                          fallbackIcon: mediaKindIcon(postMediaKind(post)),
                        ),
                      ),
                      PostType.image =>
                        post.ext == 'ugoira' ||
                                post.allTags.any(
                                  (tag) => tag.toLowerCase() == 'ugoira',
                                )
                            ? PixivUgoiraPlayer(post: post)
                            : PostDetailImage(post: post),
                    },
            ),
          ),
        ),
      ),
    );
  }
}
