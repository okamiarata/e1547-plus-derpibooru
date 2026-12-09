import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';

class TagGesture extends StatelessWidget {
  const TagGesture({
    super.key,
    required this.child,
    required this.tag,
    this.safe = true,
    this.wiki = false,
  });

  final bool safe;
  final bool wiki;
  final String tag;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    void sheet() => showTagSearchPrompt(context: context, tag: tag);

    return InkWell(
      borderRadius: BorderRadius.circular(4),
      onTap: () async {
        final Client client = context.read<Client>();
        Traits traits = client.traits.value;
        if (wiki || (safe && traits.denylist.contains(tag))) {
          sheet();
        } else {
          final int? tailspaceTagId = isTailspaceHost(client.identity.host)
              ? tailspaceTagIdForName(tag)
              : null;
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => Provider<Client>.value(
                value: client,
                child: PostsPage(
                  params: PostParams(
                    tags: tailspaceTagId == null ? tag : 'tag:$tailspaceTagId',
                  ),
                ),
              ),
            ),
          );
        }
      },
      onLongPress: sheet,
      onSecondaryTap: sheet,
      child: child,
    );
  }
}
