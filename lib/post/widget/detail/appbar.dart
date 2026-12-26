import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

class PostDetailAppBar extends StatelessWidget implements PreferredSizeWidget {
  const PostDetailAppBar({super.key, required this.post});

  final Post post;

  @override
  Size get preferredSize => const Size.fromHeight(defaultAppBarHeight);

  @override
  Widget build(BuildContext context) {
    return DismissFade(
      child: TransparentAppBar(
        child: DefaultAppBar(
          actions: [
            // §1055: options sheet, no anchored menu.
            IconButton(
              icon: const Icon(Icons.more_vert),
              tooltip: context.tr('Options'),
              onPressed: () => showPostOptionsSheet(context, post),
            ),
          ],
        ),
      ),
    );
  }
}
