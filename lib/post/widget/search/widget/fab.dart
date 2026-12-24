import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';

/// §709 (Okami 2026-12-18): Gallery search is the
/// yellow bubble at the bottom, not a magnifier on
/// top — this corrects the §698 reading. Same
/// tags/filters prompt as before, on Gallery
/// Home/Search/Favourites.
///
/// §941 (Okami 2026-12-23): the advanced options are
/// per source — the booru set only on booru-family
/// sources, each other source's own verified options
/// or none. The bubble itself never changes.
class PostsPageFab extends StatelessWidget {
  const PostsPageFab({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PostParamsController>();
    if (!controller.canSearch) return const SizedBox.shrink();
    final identity = context.watch<Client>().identity;
    final advanced = PostParams.tagsFilterFor(
      identity.host,
      headers: identity.headers,
    );
    return SearchPromptFab(
      tags: controller.value.toQuery(),
      onSubmit: (value) =>
          controller.update((p) => p.copyWith(tags: value['tags'])),
      filters: [
        PrimaryFilterConfig(
          filter: TagSearchFilterTag(tag: 'tags', name: 'Tags'),
          filters: [?advanced],
        ),
      ],
    );
  }
}
