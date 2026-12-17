import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

/// The three pool view modes for a loaded post list (the
/// synthetic folder/character/artist pools): grid, downward
/// reading with every page in order at natural aspect, and
/// sideways page-by-page with counter. Same selector and
/// preference as Creator/Fiction Comics and Gallery pools.
class PoolPostsView extends StatefulWidget {
  const PoolPostsView({
    super.key,
    required this.posts,
    required this.mode,
    required this.onTapPost,
    this.shrinkWrap = false,
  });

  final List<Post> posts;
  final ComicViewMode mode;
  final ValueChanged<int> onTapPost;

  /// Inside an outer scroll view (Pixiv collection info below
  /// the works, §102): grid/vertical size to content and the
  /// sideways reader takes a fixed page height.
  final bool shrinkWrap;

  @override
  State<PoolPostsView> createState() => _PoolPostsViewState();
}

class _PoolPostsViewState extends State<PoolPostsView> {
  final PageController _controller = PageController();
  int _index = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final List<Post> posts = widget.posts;
    final Widget view = switch (widget.mode) {
      ComicViewMode.grid => GridView.builder(
        shrinkWrap: widget.shrinkWrap,
        physics: widget.shrinkWrap
            ? const NeverScrollableScrollPhysics()
            : null,
        padding: const EdgeInsets.all(12),
        gridDelegate: customGridDelegate(
          context,
          aspectRatio: 0.72,
          spacing: 12,
        ),
        itemCount: posts.length,
        itemBuilder: (context, i) =>
            PostTile(post: posts[i], onTap: () => widget.onTapPost(i)),
      ),
      ComicViewMode.vertical => ListView.builder(
        shrinkWrap: widget.shrinkWrap,
        physics: widget.shrinkWrap
            ? const NeverScrollableScrollPhysics()
            : null,
        // §141: loaded pages stay alive; next pages start
        // loading before they reach the screen.
        scrollCacheExtent: const ScrollCacheExtent.pixels(2400),
        itemCount: posts.length,
        itemBuilder: (context, i) => InkWell(
          key: ValueKey('pool-page-$i-${posts[i].id}'),
          onTap: () => widget.onTapPost(i),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ImageCacheSizeProvider(
                size: 1200,
                child: PostComicTile(
                  post: posts[i],
                  onTap: () => widget.onTapPost(i),
                  size: postComicReadDownSize(posts[i]),
                  keepAlive: true,
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  '${i + 1} / ${posts.length} · '
                  '${posts[i].description.split('\n').first}',
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
      ComicViewMode.lateral => SizedBox(
        height: widget.shrinkWrap ? 560 : null,
        child: Stack(
          children: [
            SidewaysPageScope(
              controller: _controller,
              counterCount: posts.length,
              child: PageView.builder(
                controller: _controller,
                itemCount: posts.length,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (context, i) => LateralComicPage(
                  pageKey: posts[i].id,
                  child: ImageCacheSizeProvider(
                    size: 1600,
                    child: PostComicTile(
                      post: posts[i],
                      onTap: () => widget.onTapPost(i),
                      keepAlive: true,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 12,
              bottom: 12,
              child: LayoutBuilder(
                builder: (context, constraints) => constraints.maxWidth >= 700
                    ? const SizedBox.shrink()
                    : LateralPageCounter(
                        index: _index.clamp(0, posts.length - 1),
                        count: posts.length,
                      ),
              ),
            ),
          ],
        ),
      ),
    };
    // §496: last page clear above the playback bar,
    // only while the player is open. Shrink-wrapped
    // inside an outer scroll, the outer body owns the
    // end padding instead.
    return widget.shrinkWrap ? view : PlaybackBodyPadding(child: view);
  }
}
