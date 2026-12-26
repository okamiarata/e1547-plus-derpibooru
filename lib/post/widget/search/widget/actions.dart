import 'package:collection/collection.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/widget/creator_comics.dart';
import 'package:e1547/studio/widget/tag_actions.dart';
import 'package:e1547/studio/widget/wiki_reader.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';

class TagListActions extends StatelessWidget {
  const TagListActions({
    super.key,
    required this.tag,
    this.showComicsActions = true,
    this.profileMode = false,
    this.compactSubscribe = false,
  });

  /// §345 post detail beside the artist name: only the
  /// Subscribe/Unsubscribe button, compact; Save/Block/
  /// Notify stay on the profile/tag prompt.
  final bool compactSubscribe;

  /// Creator profile (Okami 2026-12-12): the same follow/
  /// bookmark mechanisms, labelled Subscribe/Save on the
  /// profile itself — not only on the artist tag. Wiki/
  /// comics/contact extras hide; Block stays.
  final bool profileMode;

  final String tag;

  /// Pool About already renders its own adjacent Creator/
  /// Fiction pair; suppress the tag pair there so the two
  /// destinations never duplicate at opposite ends.
  final bool showComicsActions;

  @override
  Widget build(BuildContext context) {
    if (wikiMetaTags.any((prefix) => tag.startsWith(prefix))) {
      return const SizedBox.shrink();
    }
    return Consumer<Client>(
      builder: (context, client, child) {
        final query = client.follows.useAll(
          query: FollowsQuery(tags: tag).toQuery(),
        );
        return QueryBuilder(
          query: query,
          builder: (context, followState) => ValueListenableBuilder(
            valueListenable: client.traits,
            builder: (context, traits, child) {
              final Follow? follow = followState.data?.firstWhereOrNull(
                (f) => f.tags.toLowerCase() == tag.toLowerCase(),
              );
              final bool hasFollow = follow != null;

              final bool following =
                  hasFollow &&
                  const [
                    FollowType.update,
                    FollowType.notify,
                  ].contains(follow.type);

              final bool notifying =
                  hasFollow && follow.type == FollowType.notify;
              final bool bookmarked =
                  hasFollow && follow.type == FollowType.bookmark;
              // An F-List kink search tag
              // (`custom_fetish:(Underage, Characters)`) blocks
              // as its normalized form, the one list posts
              // carry; the raw form in the denylist never
              // matched (Okami 2026-12-12). Both forms count
              // as blocked and Unblock removes both. The
              // block is local only, never on the account.
              final String? canonicalBlockTag = fListCanonicalBlockTag(tag);
              final Set<String> blockForms = {
                tag,
                if (canonicalBlockTag != null) canonicalBlockTag,
              };
              final bool denied = traits.denylist.any(blockForms.contains);

              Future<void> applyFollowMutation(FollowType type) async {
                final bool removing =
                    hasFollow &&
                    (follow.type == type ||
                        (follow.type == FollowType.notify &&
                            type == FollowType.update));
                if (hasFollow) {
                  if (removing) {
                    await client.follows.delete(follow.id);
                  } else {
                    await client.follows.update(id: follow.id, type: type);
                  }
                } else {
                  await client.follows.create(tags: tag, type: type);
                }
                if (denied && !removing) {
                  client.traits.value = traits.copyWith(
                    denylist: traits.denylist
                        .whereNot(blockForms.contains)
                        .toList(),
                  );
                }
                query.invalidate();
              }

              return AnimatedSwitcher(
                duration: defaultAnimationDuration,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CrossFade(
                      // Profile mode always shows Subscribe/Save:
                      // a creator both followed and denylisted
                      // (e.g. blocked from the tag prompt while
                      // subscribed) otherwise lost every button
                      // on their profile (FurAffinity, Okami
                      // 2026-12-12). Subscribing clears the
                      // denylist entry below.
                      showChild: profileMode || !denied,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ActionButton(
                            compact: compactSubscribe,
                            // §422/§519: Subscribe white/onSurface, subscribed
                            // accent/yellow.
                            // §519: unsubscribed uses the
                            // shared onSurface default.
                            color: following
                                ? Theme.of(context).colorScheme.primary
                                : null,
                            icon: following
                                ? const Icon(Icons.person_remove_alt_1)
                                : const Icon(Icons.person_add_alt_1),
                            label: Text(
                              profileMode
                                  ? (following ? 'Unsubscribe' : 'Subscribe')
                                  : (following ? 'Unfollow' : 'Follow'),
                            ),
                            onTap: () => applyFollowMutation(FollowType.update),
                          ),
                          if (!compactSubscribe)
                            CrossFade(
                              showChild: following,
                              child: ActionButton(
                                icon: notifying
                                    ? const Icon(Icons.notifications_active)
                                    : const Icon(Icons.notifications_none),
                                label: notifying
                                    ? Text(context.tr('Mute'))
                                    : Text(context.tr('Notify')),
                                onTap: () async {
                                  if (!hasFollow) return;
                                  await client.follows.update(
                                    id: follow.id,
                                    type: notifying
                                        ? FollowType.update
                                        : FollowType.notify,
                                  );
                                  query.invalidate();
                                },
                              ),
                            ),
                          if (!compactSubscribe)
                            ActionButton(
                              icon: bookmarked
                                  ? const Icon(Icons.turned_in)
                                  : const Icon(Icons.turned_in_not),
                              label: Text(
                                profileMode
                                    ? (bookmarked ? 'Saved' : 'Save')
                                    : (bookmarked ? 'Unbookmark' : 'Bookmark'),
                              ),
                              onTap: () =>
                                  applyFollowMutation(FollowType.bookmark),
                            ),
                          // Part C: the tag's wiki page, in the
                          // in-app reader — resolved by tag name
                          // against the current source's wiki
                          // (see [openTagWikiPage]); a tag with
                          // no wiki page shows a message, never
                          // a browser and never a crash.
                          if (!profileMode)
                            ActionButton(
                              icon: const Icon(Icons.menu_book),
                              label: Text(context.tr('Watch in wiki')),
                              onTap: () => openTagWikiPage(context, tag: tag),
                            ),
                          // Pool/comic/series tags: send the
                          // whole pool to Creator Comics
                          // (Derpibooru/Furbooru/Tantabus/
                          // e621/blep), fetching every page
                          // in reading order.
                          if (showComicsActions &&
                              (tag.startsWith('comic:') ||
                                  tag.startsWith('series:') ||
                                  tag.startsWith('pool:')))
                            SendToComicsButtons(
                              onSend: (scope) async {
                                try {
                                  final List<Post> posts = [];
                                  final String order = tag.startsWith('pool:')
                                      ? 'order:pool'
                                      : 'order:id';
                                  for (int page = 1; page <= 10; page++) {
                                    final List<Post> batch = await client.posts
                                        .page(
                                          page: page,
                                          limit: 100,
                                          query: {'tags': '$tag $order'},
                                        );
                                    posts.addAll(batch);
                                    if (batch.length < 100) break;
                                  }
                                  if (posts.isEmpty) {
                                    throw StateError('no pages loaded');
                                  }
                                  final List<CreatorComicPage> pages = [
                                    for (final Post post in posts)
                                      creatorComicPageFromPost(
                                        post,
                                        host: client.host,
                                      ),
                                  ];
                                  final bool added =
                                      await sendToComicsDestination(
                                        context,
                                        CreatorComic(
                                          id: 'pool:${client.host}:$tag',
                                          title: tag
                                              .substring(tag.indexOf(':') + 1)
                                              .replaceAll('_', ' '),
                                          coverUrl:
                                              pages.firstOrNull?.previewUrl ??
                                              pages.firstOrNull?.sampleUrl,
                                          pages: pages,
                                          nsfw: posts.any(
                                            (post) => post.rating != Rating.s,
                                          ),
                                          sourceKey: 'pool:${client.host}:$tag',
                                          scope: scope,
                                        ),
                                      ) ??
                                      false;
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          added
                                              ? 'Sent to Comics'
                                              : 'Already in Comics',
                                        ),
                                      ),
                                    );
                                  }
                                } on Object catch (error) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Could not send to Comics: $error',
                                        ),
                                      ),
                                    );
                                  }
                                }
                              },
                            ),
                        ],
                      ),
                    ),
                    if (!compactSubscribe)
                      CrossFade(
                        // Profile mode always shows Block/Unblock
                        // too (blocking deletes the follow in
                        // the tap handler below); hiding it while
                        // subscribed left FurAffinity profiles
                        // with no block button (Okami 2026-12-12).
                        showChild: profileMode || !hasFollow,
                        child: ActionButton(
                          icon: CrossFade(
                            showChild: denied,
                            secondChild: const Icon(Icons.block),
                            child: const Icon(Icons.check),
                          ),
                          label: denied
                              ? Text(context.tr('Unblock'))
                              : Text(context.tr('Block')),
                          onTap: () async {
                            // Hard prohibited category (Okami,
                            // 2026-12-12): this tag is already
                            // prohibited in the app on Pixiv/
                            // F-List; Block only confirms it, no
                            // editable blacklist entry is written
                            // and Unblock cannot bring it back.
                            if ((isPixivHost(client.host) ||
                                    isFListHost(client.host)) &&
                                (isProhibitedTag(tag) ||
                                    (canonicalBlockTag != null &&
                                        isProhibitedTag(canonicalBlockTag)))) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(prohibitedContentMessage),
                                ),
                              );
                              return;
                            }
                            if (denied) {
                              await client.accounts.push(
                                traits: traits.copyWith(
                                  denylist: traits.denylist
                                      .whereNot(blockForms.contains)
                                      .toList(),
                                ),
                              );
                            } else {
                              if (hasFollow) {
                                await client.follows.delete(follow.id);
                                query.invalidate();
                              }
                              await client.accounts.push(
                                traits: traits.copyWith(
                                  denylist: [
                                    ...traits.denylist,
                                    canonicalBlockTag ?? tag,
                                  ],
                                ),
                              );
                            }
                          },
                        ),
                      ),
                    // Round 25: link the tag to a character or a
                    // contact — next to Follow / Bookmark. A pool
                    // tag (`pool:<id>`) is not a character or
                    // artist tag, so the buttons hide for it.
                    // §425: labelled like every other action
                    // in the tag sheet (Okami) — icon-only
                    // pets/person buttons did not say what
                    // they do. The header actions scroll
                    // horizontally, so the labels fit.
                    if (!profileMode && !tag.startsWith('pool:')) ...[
                      ActionButton(
                        icon: const Icon(Icons.pets),
                        label: Text(context.tr('Characters')),
                        onTap: () => showAddTagToCharacterDialog(
                          context,
                          tag: tag,
                          host: client.host,
                        ),
                      ),
                      ActionButton(
                        icon: const Icon(Icons.person_add),
                        label: Text(context.tr('Contact')),
                        onTap: () => showAddTagToContactDialog(
                          context,
                          tag: tag,
                          host: client.host,
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class RemoveTagAction extends StatelessWidget {
  const RemoveTagAction({super.key, required this.tag});

  final String tag;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PostParamsController>();

    return ActionButton(
      icon: const Icon(Icons.search_off),
      label: Text(context.tr('Remove')),
      onTap: () {
        Navigator.of(context).maybePop();
        controller.removeTag(tag);
      },
    );
  }
}

class AddTagAction extends StatelessWidget {
  const AddTagAction({super.key, required this.tag});

  final String tag;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PostParamsController>();

    return ActionButton(
      icon: const Icon(Icons.zoom_in),
      label: Text(context.tr('Add')),
      onTap: () {
        Navigator.of(context).maybePop();
        controller.addTag(tag);
      },
    );
  }
}

class SubtractTagAction extends StatelessWidget {
  const SubtractTagAction({super.key, required this.tag});

  final String tag;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PostParamsController>();

    return ActionButton(
      icon: const Icon(Icons.zoom_out),
      label: Text(context.tr('Subtract')),
      onTap: () {
        Navigator.of(context).maybePop();
        controller.subtractTag(tag);
      },
    );
  }
}

class TagSearchActions extends StatelessWidget {
  const TagSearchActions({super.key, required this.tag});

  final String tag;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PostParamsController>();
    // §1048: MyGallery plain words title-match, so
    // adding a clicked tag adds `tag:<name>`; the
    // site has no verified tag exclusion, so no
    // Subtract there.
    final Client? client = context.read<Client?>();
    final bool myGallery =
        client != null && isMyGalleryHost(client.identity.host);
    final String effective = myGallery
        ? 'tag:${tag.replaceAll(' ', '_')}'
        : tag;

    if (tag.contains(' ') && !myGallery) {
      return const SizedBox.shrink();
    }

    bool isSearched = controller.hasTag(effective);

    if (isSearched) {
      return RemoveTagAction(tag: effective);
    } else {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AddTagAction(tag: effective),
          if (!myGallery) SubtractTagAction(tag: tag),
        ],
      );
    }
  }
}
