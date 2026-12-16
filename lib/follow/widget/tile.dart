import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/widget/element_tile.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

class FollowTile extends StatelessWidget {
  const FollowTile({super.key, required this.follow});

  final Follow follow;

  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    PromptActionController? promptController = PromptActions.maybeOf(context);
    bool active = follow.latest != null && follow.thumbnail != null;

    void editTitle() {
      promptController!.show(
        context,
        ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: Theme.of(context).isDesktop ? 600 : 0,
          ),
          child: ControlledTextField(
            labelText: 'Follow title',
            actionController: promptController,
            textController: TextEditingController(text: follow.name),
            submit: (value) {
              String? title = value.trim();
              if (follow.title != value) {
                client.follows.update(id: follow.id, title: title);
              }
            },
          ),
        ),
      );
    }

    void edit() {
      promptController!.show(
        context,
        EditTagPrompt(
          onSubmit: (value) async {
            value = value.trim();
            if (value.isNotEmpty) {
              try {
                await client.follows.update(id: follow.id, tags: value);
              } on FollowTagsTakenException {
                throw const ActionControllerException(
                  message: 'Already followed',
                );
              }
            } else {
              await client.follows.delete(follow.id);
            }
          },
          actionController: promptController,
          tag: follow.tags,
          title: context.tr('Edit follow'),
        ),
      );
    }

    Widget contextMenu() {
      bool notified = follow.type == FollowType.notify;
      bool bookmarked = follow.type == FollowType.bookmark;

      return PopupMenuButton<VoidCallback>(
        icon: const Icon(Icons.more_vert, color: Colors.white),
        onSelected: (value) => value(),
        itemBuilder: (context) => [
          if ((follow.unseen ?? 0) > 0)
            PopupMenuTile(
              value: () => client.follows.markSeen(follow.id),
              title: context.tr('Mark as read'),
              icon: Icons.mark_email_read,
            ),
          if (PlatformCapabilities.hasNotifications && !bookmarked)
            PopupMenuTile(
              value: () => client.follows.update(
                id: follow.id,
                type: !notified ? FollowType.notify : FollowType.update,
              ),
              title: notified
                  ? 'Disable notifications'
                  : 'Enable notifications',
              icon: notified
                  ? Icons.notifications_off
                  : Icons.notifications_active,
            ),
          if (!PlatformCapabilities.hasNotifications || !notified)
            PopupMenuTile(
              value: () => client.follows.update(
                id: follow.id,
                type: !bookmarked ? FollowType.bookmark : FollowType.update,
              ),
              title: bookmarked ? 'Subscribe' : 'Bookmark',
              icon: bookmarked ? Icons.person_add : Icons.bookmark,
            ),
          if (promptController != null && follow.tags.split(' ').length > 1)
            PopupMenuTile(
              value: editTitle,
              title: context.tr('Rename'),
              icon: Icons.label,
            ),
          if (promptController != null)
            PopupMenuTile(
              value: edit,
              title: context.tr('Edit'),
              icon: Icons.edit,
            ),
          PopupMenuTile(
            value: () => client.follows.delete(follow.id),
            title: context.tr('Unfollow'),
            icon: Icons.person_remove,
          ),
        ],
      );
    }

    String getStatusText() {
      int unseen = follow.unseen ?? 0;
      String text = unseen.toString();
      if (unseen >= 5) {
        text += '+';
      }
      text += ' new post';
      if (unseen > 1) {
        text += 's';
      }
      return text;
    }

    // §589: Subscriptions wear the agreed post design
    // (ElementTile, §414/§498): cover fills the tile and
    // name/status sit on the semi-transparent strip, never
    // in a block below the cover that the grid clipped.
    final List<String> subtitleParts = [
      if ((follow.unseen ?? 0) > 0) getStatusText(),
      if (follow.alias != null) 'alias ${follow.alias}',
      if (follow.title != null && follow.tags.split(' ').length > 1)
        tagToTitle(follow.tags),
    ];
    final bool notified = follow.type == FollowType.notify;
    return AspectRatio(
      aspectRatio: 1 / 1.2,
      child: SelectionItemOverlay<Follow>(
        item: follow,
        child: ElementTile(
          cover: active
              ? Hero(
                  tag: PostLinking.getPostLink(follow.latest!),
                  child: CachedNetworkImage(
                    imageUrl: follow.thumbnail!,
                    errorWidget: defaultErrorBuilder,
                    fit: BoxFit.cover,
                    width: double.infinity,
                    height: double.infinity,
                    cacheManager: context.read<BaseCacheManager>(),
                  ),
                )
              : const Center(child: Icon(Icons.image_not_supported_outlined)),
          title: follow.name,
          subtitleWidget: subtitleParts.isEmpty && !notified
              ? null
              : Row(
                  children: [
                    if (notified)
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Icon(
                          follow.type.icon,
                          color: Colors.white70,
                          size: 14,
                        ),
                      ),
                    Expanded(
                      child: Text(
                        subtitleParts.join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
          sectionIcon: switch (subscriptionClassOf(follow.tags)) {
            SubscriptionClass.tags => Icons.sell,
            SubscriptionClass.pools => Icons.auto_stories,
            SubscriptionClass.artists => Icons.person,
          },
          sourceIcon: SiteFavicon(url: client.identity.host, size: 18),
          playable:
              active && mediaKindForName(follow.thumbnail) == MediaKind.video,
          menuWidget: contextMenu(),
          onTap: () {
            final poolId = poolRegex()
                .firstMatch(follow.tags)
                ?.namedGroup('id');
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) => poolId != null
                    ? PoolLoadingPage(
                        int.parse(poolId),
                        orderByOldest: (follow.unseen ?? 0) == 0,
                      )
                    : PostsPage(params: PostParams(tags: follow.tags)),
              ),
            );
          },
        ),
      ),
    );
  }
}
