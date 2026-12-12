import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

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
    return switch (widget.mode) {
      ComicViewMode.grid => GridView.builder(
        shrinkWrap: widget.shrinkWrap,
        physics: widget.shrinkWrap
            ? const NeverScrollableScrollPhysics()
            : null,
        padding: const EdgeInsets.all(12),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 220,
          childAspectRatio: 0.72,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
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
        itemCount: posts.length,
        itemBuilder: (context, i) => InkWell(
          onTap: () => widget.onTapPost(i),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PostComicTile(post: posts[i], onTap: () => widget.onTapPost(i)),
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
            PageView.builder(
              controller: _controller,
              itemCount: posts.length,
              onPageChanged: (i) => setState(() => _index = i),
              itemBuilder: (context, i) => Center(
                child: SingleChildScrollView(
                  child: PostComicTile(
                    post: posts[i],
                    onTap: () => widget.onTapPost(i),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 12,
              bottom: 12,
              child: Chip(
                label: Text(
                  '${_index.clamp(0, posts.length - 1) + 1} / ${posts.length}',
                ),
              ),
            ),
          ],
        ),
      ),
    };
  }
}
