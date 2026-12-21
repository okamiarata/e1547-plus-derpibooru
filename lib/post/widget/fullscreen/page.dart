import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

class PostFullscreen extends StatelessWidget {
  const PostFullscreen({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    return PostHistoryConnector(
      post: post,
      child: PostVideoRoute(
        post: post,
        stopOnDispose: false,
        child: PostFullscreenFrame(
          post: post,
          child: PostImageOverlay(
            post: post,
            builder: (context) {
              switch (post.type) {
                case PostType.image:
                  if (post.ext == 'ugoira' ||
                      post.allTags.any(
                        (tag) => tag.toLowerCase() == 'ugoira',
                      )) {
                    return Center(
                      child: ContentHero(
                        tag: post.link,
                        content: FittedContent(
                          fit: BoxFit.contain,
                          aspectRatio: post.safeAspectRatio,
                        ),
                        child: PixivUgoiraPlayer(post: post),
                      ),
                    );
                  }
                  return _PostFullscreenImage(post: post);
                case PostType.audio:
                  // Complete audio viewer: cover thumbnail ->
                  // profile -> source icon, play and bar,
                  // never a black screen with a loose play.
                  return Center(
                    child: ContentHero(
                      tag: post.link,
                      content: const FittedContent(
                        fit: BoxFit.contain,
                        aspectRatio: 1,
                      ),
                      child: post.file == null
                          ? AspectRatio(
                              aspectRatio: 1,
                              child: PostAudioCover(
                                post: post,
                                fit: BoxFit.contain,
                              ),
                            )
                          : MediaAudioPlayer(
                              // §603: shared playback bar
                              // design overlays fullscreen.
                              showBar: false,
                              url: post.file!,
                              cover: PostAudioCover(
                                post: post,
                                fit: BoxFit.contain,
                              ),
                            ),
                    ),
                  );
                case PostType.video:
                  // §834: an embed/episode player fills the
                  // app fullscreen directly (centered
                  // contained stage in both orientations,
                  // §790/§798) — never the detail's 16:9
                  // band with «Open externally» inside a
                  // square hero box, which banded portrait
                  // and cropped landscape (Okami captures
                  // 2026-12-20 22:23 CST). This is the one
                  // fullscreen; the player's own button is
                  // locked out (§834).
                  if (post.file != null && isEmbedPlayerUrl(post.file!)) {
                    return SizedBox.expand(
                      child: PostVideoWidget(post: post, fill: true),
                    );
                  }
                  VideoPlayer? player = post.getVideo(context);
                  return Center(
                    child: ContentHero(
                      tag: post.link,
                      content: FittedContent(
                        fit: BoxFit.contain,
                        aspectRatio: post.safeAspectRatio,
                      ),
                      child: player != null
                          ? VideoGestures(
                              player: player,
                              child: PostVideoWidget(post: post),
                            )
                          : PostVideoWidget(post: post),
                    ),
                  );
                case PostType.unsupported:
                  return Center(
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: PostAudioCover(
                        post: post,
                        fit: BoxFit.contain,
                        fallbackIcon: Icons.public,
                      ),
                    ),
                  );
              }
            },
          ),
        ),
      ),
    );
  }
}

class _PostFullscreenImage extends StatefulWidget {
  const _PostFullscreenImage({required this.post});

  final Post post;

  @override
  State<_PostFullscreenImage> createState() => _PostFullscreenImageState();
}

class _PostFullscreenImageState extends State<_PostFullscreenImage> {
  final ZoomController zoom = ZoomController();
  final ImageLoadController load = ImageLoadController();

  @override
  void dispose() {
    zoom.dispose();
    load.dispose();
    super.dispose();
  }

  void onSpare(Offset spare) =>
      DismissController.maybeOf(context)?.push(spare.dy);

  void onSpareEnd(Velocity velocity) {
    final DismissController? dismiss = DismissController.maybeOf(context);
    if (dismiss != null && dismiss.release(velocity.pixelsPerSecond.dy)) {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final Post post = widget.post;
    final Size content = Size(post.width.toDouble(), post.height.toDouble());
    return Stack(
      fit: StackFit.expand,
      children: [
        DismissPointers(
          child: DismissTransform(
            child: Zoomable(
              controller: zoom,
              content: content,
              onSpare: onSpare,
              onSpareEnd: onSpareEnd,
              onSpareCancel: () => DismissController.maybeOf(context)?.settle(),
              child: Center(
                child: AspectRatio(
                  aspectRatio: content.aspectRatio,
                  child: ContentHero(
                    tag: post.link,
                    content: FittedContent(
                      fit: BoxFit.contain,
                      aspectRatio: content.aspectRatio,
                    ),
                    child: PostImageWidget(
                      post: post,
                      fit: BoxFit.contain,
                      size: PostImageSize.file,
                      lowResCacheSize: context.watch<ImageCacheSize?>()?.size,
                      load: load,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        // §613 zoom buttons in the same bottom-right row
        // as the arrows (GalleryButtons), left of them.
        Positioned(
          right: 108,
          bottom: 12,
          child: LayoutBuilder(
            builder: (context, constraints) =>
                MediaQuery.sizeOf(context).width >= 700
                ? ZoomButtons(controller: zoom)
                : const SizedBox.shrink(),
          ),
        ),
        DismissFade(
          child: ImageLoadOverlay(
            load: load,
            moves: zoom.transformation,
            locate: (size) => switch (containedRect(content, size)) {
              final Rect image => MatrixUtils.transformRect(
                zoom.transformation.value,
                image,
              ),
              null => null,
            },
          ),
        ),
      ],
    );
  }
}
