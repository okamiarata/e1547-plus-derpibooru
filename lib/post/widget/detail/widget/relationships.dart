import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

class RelationshipDisplay extends StatelessWidget {
  const RelationshipDisplay({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    // §409 Creator Parent/Children come from its folder.
    if (CreatorDetailScope.of(context) != null) {
      return const SizedBox.shrink();
    }
    final int? parentId = post.relationships.parentId;
    final List<int> children = (post.relationships.hasActiveChildren ?? true)
        ? post.relationships.children
        : const [];
    if (parentId == null && children.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (parentId != null) ...[
          RelationHeader(title: context.tr('Parent')),
          PostRelationTile(id: parentId),
          const Divider(),
        ],
        if (children.isNotEmpty) ...[
          RelationHeader(title: context.tr('Children'), count: children.length),
          SizedBox(
            height: postRelationPreviewSize,
            child: ScrollEdgeFade(
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: children.length,
                itemBuilder: (context, index) => PostRelationPreview(
                  id: children[index],
                  onTap: () =>
                      isTailspaceHost(context.read<Client>().identity.host)
                      ? pushPostLoadingPage(context, children[index])
                      : pushPostGallery(
                          context,
                          params: PostParams(
                            tags: 'parent:${post.id} order:id',
                          ),
                          initialPostId: children[index],
                        ),
                ),
              ),
            ),
          ),
          const Divider(),
        ],
      ],
    );
  }
}
