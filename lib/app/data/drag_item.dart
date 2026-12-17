import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/post/data/post.dart';

/// §606: one draggable element inside the app (a post tile
/// today). It carries the exact panel context it came
/// from — mode and source/account — so dropping it on a
/// tab, the split panel or a compatible section opens or
/// files it with that identity, never a guessed one, and
/// never duplicates a manual item.
class FluffyDragItem {
  const FluffyDragItem({
    required this.post,
    required this.mode,
    required this.identityId,
  });

  final Post post;
  final DrawerMode mode;

  /// Source/account of the panel the drag started in
  /// (0 = primary source at drag time).
  final int identityId;
}
