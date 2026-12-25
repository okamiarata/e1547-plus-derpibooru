import 'dart:math';

import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// §682 wide/tablet detail sidebar top inset: the body
/// extends behind the transparent app bar (options ⋮ +
/// source switcher at the right, over the sidebar), so
/// the first sidebar section (Parent/Pools) must start
/// below status bar + app bar. A fixed 56 overlapped
/// them on tablet (Okami 2026-12-18).
double postDetailSideBarTopInset(double paddingTop) =>
    paddingTop + defaultAppBarHeight + 8;

/// §405: marks a Multimedia item (local file, radio,
/// streaming, direct link) shown in the full Gallery
/// detail from a synthetic post: artist/tags/player/file/
/// source render exactly like Gallery, but server actions
/// (like/favorite, recommendations) stay off because there
/// is no such post on the active source.
class MultimediaDetailScope extends InheritedWidget {
  const MultimediaDetailScope({
    super.key,
    required this.synthetic,
    this.originHost,
    this.onOpenArtist,
    this.onToggleOriginLike,
    this.originLiked,
    required super.child,
  });

  final bool synthetic;

  /// §653: exact source host of a downloaded/resolved post,
  /// independent of the ambient source in another panel/tab.
  /// Local bookmark identity uses this host when present.
  final String? originHost;

  /// §698: artist/channel profile of the origin source
  /// (Twitch/Kick/Picarto channel with its stream and
  /// clips). Null where the origin has no profile route;
  /// the artist row/tag then stays plain instead of
  /// opening a Gallery tag search with No posts.
  final VoidCallback? onOpenArtist;

  /// §879 (Okami 2026-12-21 18:01 CST: «El boton de
  /// like no esta dentro del video, solo en las
  /// listas» — Bilibili detail): the origin like
  /// write (same callback the card/bar heart uses)
  /// travelling into the synthetic detail, so the
  /// heart shows inside the video too. Null where
  /// the source has no account-synced like (§800:
  /// no local like, Bookmarks instead).
  final Future<void> Function(bool liked)? onToggleOriginLike;

  /// §879: live liked state shared by detail heart,
  /// bar heart and card (one notifier per opened
  /// item; the origin write updates it on success).
  final ValueNotifier<bool>? originLiked;

  static bool isSynthetic(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<MultimediaDetailScope>()
          ?.synthetic ??
      false;

  static String? originHostOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<MultimediaDetailScope>()
      ?.originHost;

  static VoidCallback? onOpenArtistOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<MultimediaDetailScope>()
      ?.onOpenArtist;

  static Future<void> Function(bool liked)? onToggleOriginLikeOf(
    BuildContext context,
  ) => context
      .dependOnInheritedWidgetOfExactType<MultimediaDetailScope>()
      ?.onToggleOriginLike;

  static ValueNotifier<bool>? originLikedOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<MultimediaDetailScope>()
      ?.originLiked;

  @override
  bool updateShouldNotify(MultimediaDetailScope oldWidget) =>
      synthetic != oldWidget.synthetic ||
      originHost != oldWidget.originHost ||
      onOpenArtist != oldWidget.onOpenArtist ||
      onToggleOriginLike != oldWidget.onToggleOriginLike ||
      originLiked != oldWidget.originLiked;
}

/// §409: a Creator element opened in the Gallery detail.
/// The media, artist row, description, tags, file and source
/// sections are the Gallery ones; Creator only swaps the
/// pieces Okami named: Edit where Save to Multimedia sits,
/// Notes instead of Comments, references inside From the
/// artist, folder Parent/Children and Pool, and likes only
/// for a published post link. Builders are supplied by the
/// Creator layer so this page stays source-shaped.
class CreatorDetailData {
  const CreatorDetailData({
    required this.itemKey,
    required this.artistName,
    required this.publishedLink,
    required this.synthetic,
    required this.clientMatches,
    required this.onEdit,
    this.onDelete,
    this.shareUrl,
    this.exportNotesSection,
    this.notesBuilder,
    this.fromArtistBuilder,
    this.relationshipBuilder,
    this.poolBuilder,
    this.extraBuilder,
  });

  /// Stable Creator identity (`manual:<id>` or
  /// `post:<host>:<id>`), used to link notes/references.
  final String itemKey;

  /// Artist of the imported post, or `Me` for a manual file.
  final String artistName;

  /// True only when the element carries a published post
  /// link; likes/dislikes/favourites never show without it.
  final bool publishedLink;

  /// True for a local/direct-media element with no source
  /// post behind it.
  final bool synthetic;

  /// Whether the Client in scope is the published post's
  /// own source, so server actions are safe to offer.
  final bool clientMatches;

  final VoidCallback onEdit;
  final VoidCallback? onDelete;
  final String? shareUrl;

  /// §531: resolves the complete added-notes section for
  /// Share/Export (Creator owns the notes; the post layer
  /// only appends the resolved Markdown).
  final Future<String?> Function()? exportNotesSection;
  final WidgetBuilder? notesBuilder;
  final WidgetBuilder? fromArtistBuilder;
  final WidgetBuilder? relationshipBuilder;
  final WidgetBuilder? poolBuilder;
  final WidgetBuilder? extraBuilder;
}

class CreatorDetailScope extends InheritedWidget {
  const CreatorDetailScope({
    super.key,
    required this.data,
    required super.child,
  });

  final CreatorDetailData data;

  static CreatorDetailData? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CreatorDetailScope>()?.data;

  @override
  bool updateShouldNotify(CreatorDetailScope oldWidget) =>
      data != oldWidget.data;
}

class PostDetail extends StatelessWidget {
  const PostDetail({
    super.key,
    required this.post,
    this.summary,
    this.onTapImage,
  });

  final Post post;
  final PostSummary? summary;
  final VoidCallback? onTapImage;

  Widget image(BuildContext context, Size size) {
    // §420: compact like Gallery should be — the box is
    // the media's own height, never half the screen with a
    // huge black gap under a landscape image before the
    // artist/Edit row (Creator Me/Edit capture). In
    // collapsed mode the logical height is taller, so
    // height-derived caps scale back down and the painted
    // spacing equals normal spacing scaled.
    final double scale = CollapsedContentScaleScope.of(context);
    final double effectiveHeight = size.height * scale;
    final double expectedHeight = post.ext == 'txt'
        ? 220
        : post.type == PostType.audio && post.file != null
        ? size.width
        : post.type == PostType.image || post.type == PostType.video
        ? size.width / post.safeAspectRatio
        : size.width;
    return Padding(
      // §987 (Okami 2026-12-24 16:36 CST Newgrounds
      // podcast: «El reproductor debajo del thumbnail
      // esta muy pegado a el artista»): a player bar
      // under the cover/frame needs clear separation
      // before the artist/Subscribe row, not the
      // plain-image 10.
      padding: EdgeInsets.only(
        bottom: post.type == PostType.audio || post.type == PostType.video
            ? 24
            : 10,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          // Text posts: compact cover/icon, no huge black area.
          minHeight: post.ext == 'txt'
              ? 0
              : min(effectiveHeight / 2, expectedHeight),
          maxHeight: post.ext == 'txt'
              ? 220
              : size.width > size.height
              ? max(400, effectiveHeight * 0.8)
              : double.infinity,
        ),
        child: AnimatedSize(
          duration: defaultAnimationDuration,
          child: switch (summary) {
            final PostSummary summary => Skeleton.keep(
              child: Center(
                child: ContentHero(
                  tag: PostLinking.getPostLink(summary.id),
                  content: FittedContent(
                    fit: BoxFit.contain,
                    aspectRatio: summary.safeAspectRatio,
                  ),
                  child: MediaKindOverlay(
                    kind: postMediaKind(summary),
                    prominentVideo: true,
                    child: PostImageWidget(
                      post: summary,
                      size: postDetailImageSize(summary),
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
              ),
            ),
            null => Skeleton.keep(
              keep: post is! Ghost,
              child: PostDetailImageDisplay(
                post: post,
                onTap: () {
                  PostVideoRoute.of(context).keepPlaying();
                  if (onTapImage != null) {
                    onTapImage!();
                  } else {
                    Navigator.of(context).push(
                      DismissRoute<void>(
                        builder: (_) => preserveClientRoute(
                          context,
                          PostFullscreen(post: post),
                        ),
                      ),
                    );
                  }
                },
              ),
            ),
          },
        ),
      ),
    );
  }

  Widget upperBody(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ArtistDisplay(post: post),
        DeletionDisplay(post: post),
        LikeDisplay(post: post),
        DescriptionDisplay(post: post),
      ],
    ),
  );

  Widget middleBody(BuildContext context) {
    final CreatorDetailData? creator = CreatorDetailScope.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        children: [
          // §409: Creator shows Notes where Gallery shows
          // Comments, on phone and in the wide layout alike.
          if (creator?.notesBuilder != null)
            creator!.notesBuilder!(context)
          else
            CommentDisplay(post: post),
        ],
      ),
    );
  }

  Widget lowerBody(BuildContext context) {
    final CreatorDetailData? creator = CreatorDetailScope.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        children: [
          if (creator?.relationshipBuilder != null)
            creator!.relationshipBuilder!(context)
          else
            RelationshipDisplay(post: post),
          if (creator?.poolBuilder != null)
            creator!.poolBuilder!(context)
          else
            PoolDisplay(post: post),
          if (creator?.fromArtistBuilder != null)
            creator!.fromArtistBuilder!(context)
          else
            ArtistRecommendations(post: post),
          DenylistTagDisplay(post: post),
          TagDisplay(post: post),
          FileDisplay(post: post),
          SourceDisplay(post: post),
          if (creator?.extraBuilder != null) creator!.extraBuilder!(context),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PostVideoRoute(
      post: post,
      child: PostHistoryConnector(
        post: post,
        child: ScrollToDismiss(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            extendBodyBehindAppBar: true,
            appBar: PostDetailAppBar(post: post),
            floatingActionButtonLocation: Handedness.of(
              context,
            ).floatingActionButtonLocation,
            floatingActionButton: !isSkeleton(context)
                ? DismissFade(
                    // §496: like/bookmark/+ rest just
                    // above the playback bar.
                    child: PlaybackFabPadding(
                      child: PostDetailActions(post: post),
                    ),
                  )
                : null,
            // §496: the detail body ends just above the
            // playback bar, so Sources (and everything
            // after it) can scroll clear above the player
            // instead of ending covered underneath it.
            body: PlaybackBottomInsetBuilder(
              builder: (context, playbackInset) => Padding(
                padding: EdgeInsets.only(bottom: playbackInset),
                child: MediaQuery.removeViewInsets(
                  context: context,
                  removeTop: true,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      DismissFade(
                        child: Skeleton.keep(
                          child: ColoredBox(
                            color: Theme.of(context).scaffoldBackgroundColor,
                          ),
                        ),
                      ),
                      Builder(
                        builder: (context) {
                          final size = MediaQuery.sizeOf(context);
                          if (size.width < 1000) {
                            return ListView(
                              primary: true,
                              padding: EdgeInsets.only(
                                // Text reader starts below the app bar,
                                // never under it / the source label.
                                top:
                                    MediaQuery.of(context).padding.top +
                                    (post.ext == 'txt' ? kToolbarHeight : 0),
                                bottom: kBottomNavigationBarHeight + 24,
                              ),
                              children: [
                                SkeletonIgnore(child: image(context, size)),
                                SkeletonIgnore(
                                  child: DismissFade(child: upperBody(context)),
                                ),
                                // §495: metadata first — pools,
                                // tags, file and source right after
                                // the media/artist/description,
                                // before comments/notes.
                                SkeletonIgnore(
                                  child: DismissFade(child: lowerBody(context)),
                                ),
                                SkeletonIgnore(
                                  child: DismissFade(
                                    child: middleBody(context),
                                  ),
                                ),
                              ],
                            );
                          } else {
                            double sideBarWidth;
                            if (size.width > 1400) {
                              sideBarWidth = 404;
                            } else {
                              sideBarWidth = 304;
                            }
                            return CustomScrollView(
                              primary: true,
                              slivers: [
                                SliverSkeletonIgnore(
                                  sliver: SliverCrossAxisGroup(
                                    slivers: [
                                      SliverMainAxisGroup(
                                        slivers: [
                                          SliverToBoxAdapter(
                                            child: Column(
                                              children: [
                                                image(context, size),
                                                DismissFade(
                                                  child: upperBody(context),
                                                ),
                                              ],
                                            ),
                                          ),
                                          DismissSliverFade(
                                            sliver:
                                                CreatorDetailScope.of(
                                                      context,
                                                    ) !=
                                                    null
                                                ? SliverToBoxAdapter(
                                                    child: middleBody(context),
                                                  )
                                                : SliverPostCommentSection(
                                                    postId: post.id,
                                                  ),
                                          ),
                                        ],
                                      ),
                                      SliverConstrainedCrossAxis(
                                        maxExtent: sideBarWidth,
                                        sliver: SliverToBoxAdapter(
                                          child: DismissFade(
                                            child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                SizedBox(
                                                  height:
                                                      postDetailSideBarTopInset(
                                                        MediaQuery.of(
                                                          context,
                                                        ).padding.top,
                                                      ),
                                                ),
                                                lowerBody(context),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            );
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
