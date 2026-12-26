import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

class PostFullscreenAppBar extends StatelessWidget
    implements PreferredSizeWidget {
  const PostFullscreenAppBar({
    super.key,
    required this.post,
    this.isEditing = false,
  });

  final Post post;
  final bool isEditing;

  @override
  Size get preferredSize => const Size.fromHeight(defaultAppBarHeight);

  @override
  Widget build(BuildContext context) {
    return DismissFade(
      child: TransparentAppBar(
        child: DefaultAppBar(
          actions: isEditing
              ? null
              : [
                  // §1055: options sheet, no anchored menu.
                  IconButton(
                    icon: const Icon(Icons.more_vert),
                    tooltip: context.tr('Options'),
                    onPressed: () =>
                        showPostOptionsSheet(context, post, userActions: false),
                  ),
                ],
        ),
      ),
    );
  }
}
