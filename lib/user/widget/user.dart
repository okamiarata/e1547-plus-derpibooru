import 'package:dio/dio.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/markup/markup.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/links.dart';
import 'package:e1547/studio/widget/tag_actions.dart';
import 'package:e1547/ticket/ticket.dart';
import 'package:e1547/traits/traits.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The search params listing [user]'s own uploads on [host]:
/// `user:<name>` on Danbooru-family hosts, `uploader:<name>`
/// everywhere else — Philomena answers nothing to `user:`
/// (live probe: Derpibooru `user:okamiarata` → 0 results,
/// `uploader:okamiarata` → 11).
PostParams userUploadsParams({required String host, required User user}) =>
    PostParams(tags: uploaderSearchTag(host, user.name));

/// Header name (§321): Pixiv/Bluesky keep the search key in
/// `user.name` (numeric id / handle) and the real display
/// name in `stats.levelString`; show the real name, never a
/// bare numeric id, when the parser resolved one.
String userDisplayName(User user) {
  final String? level = user.stats?.levelString?.trim();
  if (level != null &&
      level.isNotEmpty &&
      int.tryParse(user.name.trim()) != null) {
    return level;
  }
  return user.name;
}

class UserPage extends StatelessWidget {
  const UserPage({super.key, required this.user, this.summary});

  final User user;
  final UserSummary? summary;

  @override
  Widget build(BuildContext context) {
    final Client client = context.watch<Client>();
    final UserStats? stats = user.stats;
    final PostParams uploads = userUploadsParams(host: client.host, user: user);
    final PostParams favorites = PostParams(tags: 'fav:${user.name}');
    void open(PostParams params) => Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => preserveClientRoute(context, PostsPage(params: params)),
      ),
    );
    return UserHistoryConnector(
      user: user,
      child: FilterControllerProvider<PostFilter, Post>(
        create: (_) => PostFilter(client),
        keys: (_) => [client],
        child: Scaffold(
          drawer: routerDrawerFor(context),
          body: LimitedWidthLayout(
            child: Builder(
              builder: (context) => CustomScrollView(
                controller: PrimaryScrollController.of(context),
                slivers: [
                  UserSliverAppBar(
                    user: user,
                    summary: summary,
                    scrollController: PrimaryScrollController.of(context),
                  ),
                  SliverPadding(
                    padding: defaultListPadding.add(
                      LimitedWidthLayout.of(context).padding,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: SkeletonIgnore(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            UserInfo(user: user),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const SizedBox(height: 8),
                                  UserPostRow(
                                    title: context.tr('Uploads'),
                                    count: stats?.postUploadCount,
                                    params: uploads,
                                    onAll: () => open(uploads),
                                  ),
                                  UserPostRow(
                                    title: context.tr('Favorites'),
                                    count: stats?.favoriteCount,
                                    params: favorites,
                                    onAll: () => open(favorites),
                                    hidden:
                                        '${user.name} keeps their favorites '
                                        'private',
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class UserPostRow extends StatelessWidget {
  const UserPostRow({
    super.key,
    required this.title,
    required this.count,
    required this.params,
    required this.onAll,
    this.hidden,
  });

  final String title;
  final int? count;
  final PostParams params;
  final VoidCallback onAll;
  final String? hidden;

  @override
  Widget build(BuildContext context) {
    if (count == 0) return const SizedBox.shrink();
    if (isSkeleton(context)) {
      return PostRowSection.loading(title: title, onAll: onAll);
    }
    final Client client = context.watch<Client>();
    return ValueListenableBuilder<bool>(
      valueListenable: nsfwHiddenSwitch,
      builder: (context, _, _) => PagedQueryBuilder(
        query: client.posts.usePage(query: params.toQuery()),
        getItem: (id) => client.posts.useGet(id: id, vendored: true),
        builder: (context, state) => QueryFilter(
          state: state,
          builder: (context, state) {
            final List<Post>? posts = state.data?.pages.firstOrNull;
            if (posts == null) {
              if ((hidden, state.error) case (
                final String hidden,
                DioException(response: Response(statusCode: 403)),
              )) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    RelationHeader(title: title),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 12,
                      ),
                      child: Row(
                        spacing: 12,
                        children: [
                          Icon(
                            Icons.lock,
                            size: 18,
                            color: dimTextColor(context),
                          ),
                          Expanded(
                            child: Text(
                              hidden,
                              style: TextStyle(color: dimTextColor(context)),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(),
                  ],
                );
              }
              if (state.error != null) return const SizedBox.shrink();
              return PostRowSection.loading(title: title, onAll: onAll);
            }
            if (posts.isEmpty) return const SizedBox.shrink();
            return PostRowSection(
              title: title,
              count: count,
              onAll: onAll,
              children: [
                for (final Post post in posts)
                  PostRowTile(
                    post: post,
                    onTap: () => pushPostGallery(
                      context,
                      params: params,
                      initialPostId: post.id,
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class UserSliverAppBar extends StatelessWidget {
  const UserSliverAppBar({
    super.key,
    required this.user,
    this.summary,
    this.scrollController,
  });

  final User user;
  final UserSummary? summary;
  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context) {
    final UserSummary header = summary ?? user;
    final bool known = header is! Ghost;
    // §353: a summary/profile without its own avatar reuses
    // the exact URL the post detail showed for this artist.
    final String? headerAvatarUrl = resolvedAuthorAvatar(
      host: context.read<Client>().identity.host,
      username: header.name,
      avatarUrl: header.avatarUrl ?? user.avatarUrl,
    );
    return DefaultSliverAppBar(
      scrollController: scrollController,
      pinned: true,
      expandedHeight: 250,
      flexibleSpace: Builder(
        builder: (context) {
          FlexibleSpaceBarSettings settings = context
              .dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>()!;
          double extension =
              (settings.currentExtent - settings.minExtent) /
              settings.maxExtent;
          double? leadingWidth = context
              .findAncestorWidgetOfExactType<SliverAppBar>()
              ?.leadingWidth;
          return FlexibleSpaceBar(
            titlePadding: leadingWidth != null
                ? EdgeInsets.only(left: leadingWidth + 8, bottom: 16)
                : null,
            collapseMode: CollapseMode.pin,
            title: Opacity(
              opacity: 1 - (extension * 6).clamp(0, 1),
              child: Skeleton.keep(
                keep: known,
                child: Text(
                  header is User ? userDisplayName(header) : header.name,
                ),
              ),
            ),
            background: SafeArea(
              bottom: false,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    height: 100,
                    width: 100,
                    child: Skeleton.keep(
                      keep: known,
                      child: UserAvatar(
                        id: header.avatarId,
                        userId: header.id,
                        hasCroppedAvatar: header.hasCroppedAvatar,
                        avatarUrl: headerAvatarUrl,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Skeleton.keep(
                      keep: known,
                      child: Text(
                        header is User ? userDisplayName(header) : header.name,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
      actions: [_UserProfileActions(user: user)],
    );
  }
}

class _UserProfileActions extends StatelessWidget {
  const _UserProfileActions({required this.user});

  final User user;

  @override
  Widget build(BuildContext context) {
    ValueNotifier<Traits> traits = context.watch<Client>().traits;
    // Block is a local denylist entry (never written to a
    // Pixiv account: no verified block endpoint, and the
    // standing rule keeps filters in the app). The canonical
    // form is `user:!<id>`; the legacy `user:<id>` this menu
    // used to write and a hand-written `user:<name>` count as
    // blocked too, and unblocking removes every form. Sources
    // whose profiles carry no numeric id (id 0) block by name
    // instead of sharing a useless `user:0`.
    final Set<String> blockForms = {
      if (user.id > 0) ...['user:!${user.id}', 'user:${user.id}'],
      if (user.name.trim().isNotEmpty) 'user:${user.name.trim().toLowerCase()}',
    };
    final String userTag = user.id > 0
        ? 'user:!${user.id}'
        : 'user:${user.name.trim().toLowerCase()}';
    bool blocked = traits.value.denylist.any(blockForms.contains);
    final String host = context.read<Client>().identity.host;
    // SoFurry profiles live at /u/<handle>; the generic
    // /users/<name> shape 404s there (Okami 2026-12-09).
    final String profileUrl = isSoFurryHost(host)
        ? soFurryUserUrl(user.name)
        : context.read<Client>().withHost(user.link);
    return PopupMenuButton<VoidCallback>(
      icon: const Icon(Icons.more_vert),
      onSelected: (value) => value(),
      itemBuilder: (context) => [
        PopupMenuTile(
          title: context.tr('Browse'),
          icon: Icons.open_in_browser,
          value: () async => launch(profileUrl),
        ),
        PopupMenuTile(
          title: context.tr('Copy URL'),
          icon: Icons.link,
          value: () async {
            await Clipboard.setData(ClipboardData(text: profileUrl));
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  duration: const Duration(seconds: 2),
                  content: Text('Copied URL: $profileUrl'),
                ),
              );
            }
          },
        ),
        // §495: artist profiles share/export complete:
        // bio, commission info, stats, avatar and the
        // original profile link.
        PopupMenuTile(
          title: context.tr('Share'),
          icon: Icons.share_outlined,
          value: () => Share.chooseDocument(
            context,
            title: userDisplayName(user),
            subtitle: '@${user.name}',
            body: [
              if (user.about?.bio?.trim().isNotEmpty ?? false)
                user.about!.bio!.trim(),
              if (user.about?.comission?.trim().isNotEmpty ?? false)
                user.about!.comission!.trim(),
              if (user.stats?.postUploadCount != null)
                '- Uploads: ${user.stats!.postUploadCount}',
              if (user.stats?.favoriteCount != null)
                '- Favourites: ${user.stats!.favoriteCount}',
              if (user.stats?.createdAt != null)
                '- Joined: ${user.stats!.createdAt!.toIso8601String()}',
            ].join('\n\n'),
            imageUrls: [?user.avatarUrl],
            url: profileUrl,
          ),
        ),
        PopupMenuTile(
          title: context.tr('Export'),
          icon: Icons.file_download_outlined,
          value: () => Share.chooseDocument(
            context,
            export: true,
            title: userDisplayName(user),
            subtitle: '@${user.name}',
            body: [
              if (user.about?.bio?.trim().isNotEmpty ?? false)
                user.about!.bio!.trim(),
              if (user.about?.comission?.trim().isNotEmpty ?? false)
                user.about!.comission!.trim(),
              if (user.stats?.postUploadCount != null)
                '- Uploads: ${user.stats!.postUploadCount}',
              if (user.stats?.favoriteCount != null)
                '- Favourites: ${user.stats!.favoriteCount}',
              if (user.stats?.createdAt != null)
                '- Joined: ${user.stats!.createdAt!.toIso8601String()}',
            ].join('\n\n'),
            imageUrls: [?user.avatarUrl],
            url: profileUrl,
          ),
        ),
        PopupMenuTile(
          title: context.tr('Report'),
          icon: Icons.report,
          value: () => guardWithLogin(
            context: context,
            callback: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => preserveClientRoute(
                    context,
                    UserReportScreen(user: user),
                  ),
                ),
              );
            },
            error: 'You must be logged in to report users!',
          ),
        ),
        PopupMenuTile(
          title: blocked ? 'Unblock' : 'Block',
          icon: blocked ? Icons.check : Icons.block,
          value: () {
            if (blocked) {
              traits.value = traits.value.copyWith(
                denylist: traits.value.denylist
                    .where((entry) => !blockForms.contains(entry))
                    .toList(),
              );
            } else {
              traits.value = traits.value.copyWith(
                denylist: traits.value.denylist.toList()..add(userTag),
              );
            }
          },
        ),
      ],
    );
  }
}

class UserInfo extends StatelessWidget {
  const UserInfo({super.key, required this.user});

  final User user;

  @override
  Widget build(BuildContext context) {
    final Client client = context.watch<Client>();
    Widget info(
      IconData icon,
      String title,
      Object? value, {
      VoidCallback? onLongPress,
    }) {
      if (value == null) return const SizedBox();
      return UserInfoTile(
        icon: icon,
        title: title,
        value: value.toString(),
        onLongPress: onLongPress,
      );
    }

    return Expandables(
      expanded: true,
      child: Builder(
        builder: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Local NSFW/AI marks for this artist on this
            // source (never written to the account).
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: ContentMarkButtons(
                host: client.identity.host,
                artist: user.name,
              ),
            ),
            // Subscribe/Save on the creator profile itself,
            // every Gallery source (Okami 2026-12-12): the
            // shared follow/bookmark mechanisms keyed by the
            // uploader tag that lists their uploads.
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              // Wrap, not a horizontal scroll row: Subscribe,
              // Save, Block and Send to Contacts must all be
              // visible on the profile (FurAffinity showed
              // none of them, Okami 2026-12-12), wrapping to
              // the next line on narrow screens instead of
              // scrolling out of sight.
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  // §321 Follow = on the source itself;
                  // Subscribe (below) = only FluffyHoofs.
                  ArtistFollowButton(user: user),
                  TagListActions(
                    tag: uploaderSearchTag(client.host, user.name),
                    showComicsActions: false,
                    profileMode: true,
                  ),
                  // Send this creator to Contacts with the
                  // Artist category preselected (Okami
                  // 2026-12-12), deduped by tag/profile.
                  FilledButton.tonalIcon(
                    onPressed: () => showSendCreatorToContacts(
                      context,
                      name: user.name,
                      host: client.identity.host,
                      profileUrl: isSoFurryHost(client.identity.host)
                          ? soFurryUserUrl(user.name)
                          : client.withHost(user.link),
                      artistTag: uploaderSearchTag(client.host, user.name),
                      avatarUrl: resolvedAuthorAvatar(
                        host: client.identity.host,
                        username: user.name,
                        avatarUrl: user.avatarUrl,
                      ),
                    ),
                    icon: const Icon(Icons.person_add_alt),
                    label: Text(context.tr('Send to Contacts')),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
              child: Text(
                context.tr(
                  'Follow syncs with the source; Subscribe is only in FluffyHoofs (New Submissions / Timeline).',
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            if (user.about?.bio case final bio? when bio.isNotEmpty)
              Card(
                child: ExpandablePanel(
                  controller: Expandables.of(context, 'about'),
                  header: ListTile(
                    leading: Icon(Icons.person),
                    title: Text(context.tr('About')),
                  ),
                  collapsed: const SizedBox.shrink(),
                  expanded: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: DTextFold(text: bio),
                  ),
                ),
              ),
            if (user.about?.comission case final comission?
                when comission.isNotEmpty)
              Card(
                child: ExpandablePanel(
                  controller: Expandables.of(context, 'comission'),
                  header: ListTile(
                    leading: Icon(Icons.attach_money),
                    title: Text(context.tr('Comission')),
                  ),
                  collapsed: const SizedBox.shrink(),
                  expanded: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: DTextFold(text: comission),
                  ),
                ),
              ),
            Card(
              child: ExpandablePanel(
                controller: Expandables.of(context, 'info', expanded: false),
                header: const ListTile(
                  leading: Icon(Icons.info_outline),
                  title: Text('Info'),
                ),
                collapsed: const SizedBox.shrink(),
                expanded: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    children: [
                      info(
                        Icons.tag,
                        'id',
                        user.id.toString(),
                        onLongPress: () {
                          Clipboard.setData(
                            ClipboardData(text: user.id.toString()),
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              duration: const Duration(seconds: 1),
                              content: Text('Copied user id #${user.id}'),
                            ),
                          );
                        },
                      ),
                      if (user.stats case final stats?) ...[
                        info(
                          Icons.calendar_today,
                          'joined',
                          stats.createdAt != null
                              ? DateFormatting.named(stats.createdAt!)
                              : null,
                        ),
                        info(
                          Icons.shield,
                          isBlueskyHost(client.host) ? 'name' : 'rank',
                          isBlueskyHost(client.host)
                              ? stats.levelString
                              : stats.levelString?.toLowerCase(),
                        ),
                        info(Icons.upload, 'posts', stats.postUploadCount),
                        info(Icons.edit, 'edits', stats.postUpdateCount),
                        info(Icons.favorite, 'favorites', stats.favoriteCount),
                        info(
                          Icons.comment,
                          isBlueskyHost(client.host) ? 'following' : 'comments',
                          stats.commentCount,
                        ),
                        info(
                          Icons.forum,
                          isBlueskyHost(client.host) ? 'followers' : 'forum',
                          stats.forumPostCount,
                        ),
                        if (stats.poolUpdateCount case final count?
                            when count != 0)
                          info(Icons.collections, 'pool edits', count),
                        if (stats.artistUpdateCount case final count?
                            when count != 0)
                          info(Icons.brush, 'artist edits', count),
                        if (stats.wikiUpdateCount case final count?
                            when count != 0)
                          info(Icons.menu_book, 'wiki edits', count),
                        if (stats.noteUpdateCount case final count?
                            when count != 0)
                          info(Icons.sticky_note_2, 'note edits', count),
                        info(
                          Icons.trending_up,
                          'upload karma',
                          stats.uploadKarma,
                        ),
                        info(
                          Icons.hourglass_empty,
                          'upload slots',
                          stats.canUploadFree ? null : stats.uploadSlots,
                        ),
                        if ((
                              stats.positiveFeedbackCount ?? 0,
                              stats.neutralFeedbackCount ?? 0,
                              stats.negativeFeedbackCount ?? 0,
                            )
                            case (final positive, final neutral, final negative)
                            when positive + neutral + negative > 0)
                          info(
                            Icons.thumbs_up_down,
                            'feedback',
                            '$positive positive, $neutral neutral, '
                                '$negative negative',
                          ),
                        if ([
                              if (stats.canApprovePosts) 'approve posts',
                              if (stats.canUploadFree) 'unrestricted uploads',
                            ]
                            case final permissions when permissions.isNotEmpty)
                          info(
                            Icons.verified_user,
                            'permissions',
                            permissions.join(', '),
                          ),
                        if ([
                              if (stats.isBanned) 'banned',
                              if (!stats.isVerified) 'unactivated',
                            ]
                            case final status when status.isNotEmpty)
                          info(Icons.gavel, 'status', status.join(', ')),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class UserInfoTile extends StatelessWidget {
  const UserInfoTile({
    super.key,
    required this.value,
    required this.title,
    required this.icon,
    this.onLongPress,
  });

  final String value;
  final String title;
  final IconData icon;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final titleStyle = Theme.of(context).textTheme.bodyMedium!.copyWith(
      color: Theme.of(context).textTheme.bodySmall!.color,
    );
    final valueStyle = Theme.of(context).textTheme.titleMedium;

    return InkWell(
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(icon),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: titleStyle),
                  Text(value, style: valueStyle),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// §321 real Follow button: state comes from the source
/// (Pixiv/Bluesky/DeviantArt) and only changes after the
/// source answers. Sources without a verified follow route
/// show no button (Subscribe local still works; pending HAR
/// is reported, never faked). Session errors offer Sign in
/// guidance via snackbar (Edit account).
class ArtistFollowButton extends StatefulWidget {
  const ArtistFollowButton({
    super.key,
    required this.user,
    this.compact = false,
  });

  final User user;

  /// §345 post detail beside the artist name.
  final bool compact;

  @override
  State<ArtistFollowButton> createState() => _ArtistFollowButtonState();
}

class _ArtistFollowButtonState extends State<ArtistFollowButton> {
  bool? _following;
  bool _busy = false;

  /// §627: the exact source/account this artist came
  /// from, captured once. Watching the ambient Client
  /// let a later global/panel account change (split,
  /// tab, last-used source) retarget Follow/private
  /// follow of a SoFurry song to another account and
  /// 403 — origin is immutable, never active/last.
  Client? _client;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_client != null) return;
    final Client client = context.read<Client>();
    _client = client;
    if (!client.users.supportsArtistFollow) return;
    client.users
        .artistFollowState(widget.user)
        .then((value) {
          if (mounted) setState(() => _following = value);
        })
        .catchError((Object _) {
          if (mounted) setState(() => _following = null);
        });
  }

  @override
  void didUpdateWidget(ArtistFollowButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user.name != widget.user.name ||
        oldWidget.user.id != widget.user.id) {
      _following = null;
      final Client? client = _client;
      if (client != null && client.users.supportsArtistFollow) {
        client.users
            .artistFollowState(widget.user)
            .then((value) {
              if (mounted) setState(() => _following = value);
            })
            .catchError((Object _) {
              if (mounted) setState(() => _following = null);
            });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final Client client = _client ?? context.read<Client>();
    // §345: Follow only on follow-compatible sources and
    // only signed in; guests see Subscribe (local) alone.
    // §423: signed in means a stored follow session, not
    // a saved username (SoFurry website session alone
    // follows; username alone cannot).
    if (!client.users.supportsArtistFollow ||
        !client.users.hasArtistFollowSession) {
      return const SizedBox.shrink();
    }
    final bool following = _following ?? false;
    Future<void> toggle({bool privateFollow = false}) async {
      final messenger = ScaffoldMessenger.of(context);
      setState(() => _busy = true);
      try {
        await client.users.setArtistFollow(
          widget.user,
          follow: !following,
          privateFollow: privateFollow,
        );
        if (mounted) setState(() => _following = !following);
      } on Object catch (e) {
        messenger.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 5),
            content: Text(
              '$e Sign in / reconnect in Edit account, '
              'then try Follow again.',
            ),
          ),
        );
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }

    final Widget button = Tooltip(
      message: following
          ? 'Following on the source — tap to unfollow there'
          : 'Follow on the source itself (not just FluffyHoofs)',
      // §350 post detail only: icon above the label, small
      // enough to share the artist-name row. The profile
      // button keeps its regular horizontal shape.
      child: widget.compact
          ? FilledButton.tonal(
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(54, 44),
                maximumSize: const Size(54, 44),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: _busy ? null : () => toggle(),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    following
                        ? Icons.person_remove_alt_1
                        : Icons.person_add_alt_1,
                    size: 18,
                  ),
                  Text(
                    following ? 'Following' : 'Follow',
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                    style: const TextStyle(fontSize: 10, height: 1.1),
                  ),
                ],
              ),
            )
          : FilledButton.tonalIcon(
              onPressed: _busy ? null : () => toggle(),
              icon: Icon(
                following ? Icons.person_remove_alt_1 : Icons.person_add_alt_1,
              ),
              label: Text(following ? 'Following' : 'Follow'),
            ),
    );
    // §338/§623 SoFurry also offers a private follow
    // (the artist is not shown who follows them). The
    // bare lock beside Follow read as a lock, not as an
    // action (Okami): it now carries a visible Private
    // label like Follow itself, a tooltip explaining it,
    // and long-press shows that explanation — without
    // touching the function or looking like Subscribe
    // (local), which keeps its own labeled button.
    if (!following && isSoFurryHost(client.identity.host)) {
      final String privateTooltip = context.tr(
        'Private follow on SoFurry — the artist is not '
        'shown that you follow them',
      );
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          button,
          const SizedBox(width: 6),
          Tooltip(
            message: privateTooltip,
            child: Semantics(
              button: true,
              label: privateTooltip,
              child: widget.compact
                  ? FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        minimumSize: const Size(54, 44),
                        maximumSize: const Size(54, 44),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 2,
                        ),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: _busy
                          ? null
                          : () => toggle(privateFollow: true),
                      onLongPress: () => ScaffoldMessenger.of(
                        context,
                      ).showSnackBar(SnackBar(content: Text(privateTooltip))),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.lock_outline, size: 18),
                          Text(
                            context.tr('Private'),
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.fade,
                            style: const TextStyle(fontSize: 10, height: 1.1),
                          ),
                        ],
                      ),
                    )
                  : OutlinedButton.icon(
                      onPressed: _busy
                          ? null
                          : () => toggle(privateFollow: true),
                      onLongPress: () => ScaffoldMessenger.of(
                        context,
                      ).showSnackBar(SnackBar(content: Text(privateTooltip))),
                      icon: const Icon(Icons.lock_outline),
                      label: Text(context.tr('Private follow')),
                    ),
            ),
          ),
        ],
      );
    }
    return button;
  }
}
