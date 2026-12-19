import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';

/// §698: top-bar Gallery search (same prompt as the
/// old bottom bubble).
class PostsPageSearchButton extends StatelessWidget {
  const PostsPageSearchButton({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PostParamsController>();
    if (!controller.canSearch) return const SizedBox.shrink();
    return SearchPromptButton(
      tags: controller.value.toQuery(),
      onSubmit: (value) =>
          controller.update((p) => p.copyWith(tags: value['tags'])),
      filters: [
        PrimaryFilterConfig(
          filter: TagSearchFilterTag(tag: 'tags', name: 'Tags'),
          filters: [PostParams.tagsFilter],
        ),
      ],
    );
  }
}

class PostsPageFab extends StatelessWidget {
  const PostsPageFab({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PostParamsController>();
    return SearchPromptFab(
      tags: controller.value.toQuery(),
      onSubmit: (value) =>
          controller.update((p) => p.copyWith(tags: value['tags'])),
      filters: [
        PrimaryFilterConfig(
          filter: TagSearchFilterTag(tag: 'tags', name: 'Tags'),
          filters: [PostParams.tagsFilter],
        ),
      ],
    );
  }
}
