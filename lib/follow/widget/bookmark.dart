import 'package:e1547/client/client.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/post_link.dart';
import 'package:e1547/studio/data/tag_sync.dart';
import 'package:e1547/studio/widget/references.dart';
import 'package:flutter/material.dart';

/// §323: Bookmarks are posts saved locally in FluffyHoofs — the
/// local alternative to the source's like. Not Subscriptions
/// (local tags/pools/artists) and not Follow/like synced with
/// the source. Old tag bookmarks (FollowType.bookmark) are
/// kept at the bottom with a move-to-Subscriptions action;
/// they are never converted into fake posts.
class FollowsBookmarkPage extends StatefulWidget {
  const FollowsBookmarkPage({
    super.key,
    this.embeddedAllSources = false,
    this.multimediaTab,
  });

  /// §327: embedded in Feeds Gallery Favourites & Bookmarks —
  /// body only (no scaffold/FAB/legacy tags), always every
  /// Gallery source, reusing this same store/grid/search.
  final bool embeddedAllSources;

  /// §384 Multimedia Gallery Favourites & Bookmarks: the
  /// exact Feeds page filtered to audio/video — 0 Music,
  /// 1 Video, null every bookmark.
  final int? multimediaTab;

  @override
  State<FollowsBookmarkPage> createState() => _FollowsBookmarkPageState();
}

class _FollowsBookmarkPageState extends State<FollowsBookmarkPage> {
  final TextEditingController _search = TextEditingController();
  LocalBookmarkSort _sort = LocalBookmarkSort.newest;
  late bool _allSources = widget.embeddedAllSources;

  @override
  void initState() {
    super.initState();
    LocalPostBookmarks.instance.load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _addByUrl() async {
    final TextEditingController controller = TextEditingController();
    final String? url = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Bookmark a post')),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Post URL',
            hintText: 'https://…',
          ),
          onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: Text(context.tr('Bookmark')),
          ),
        ],
      ),
    );
    if (url == null || url.isEmpty || !mounted) return;
    final PublicationLinkResolution resolution = await resolvePublicationLink(
      url,
      furAffinityCookie: await furAffinitySessionCookie(context),
    );
    if (!mounted) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    switch (resolution) {
      case PublicationLinkResolved(:final post, :final host):
        if (LocalPostBookmarks.instance.isBookmarked(
          host: host,
          postId: post.id,
        )) {
          messenger.showSnackBar(
            SnackBar(content: Text(context.tr('Already bookmarked locally'))),
          );
          return;
        }
        await LocalPostBookmarks.instance.toggle(
          post: post,
          host: host,
          url: url,
        );
        messenger.showSnackBar(
          SnackBar(content: Text(context.tr('Bookmarked locally'))),
        );
      case PublicationLinkUnsupported():
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              context.tr(
                'That link is not a post on a supported source yet. Open the post in Gallery and tap the bookmark icon.',
              ),
            ),
          ),
        );
      case PublicationLinkFailed(:final message):
        messenger.showSnackBar(
          SnackBar(content: Text('Could not load that post: $message')),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final Client client = context.watch<Client>();
    final String activeHost = client.identity.host;
    final Widget body = ValueListenableBuilder<int>(
      valueListenable: LocalPostBookmarks.instance.version,
      builder: (context, _, _) => ValueListenableBuilder<bool>(
        valueListenable: context.watch<Settings>().hideNsfwPublished,
        builder: (context, nsfwHidden, _) {
          final List<LocalPostBookmark> records = LocalPostBookmarks.instance
              .records(
                host: _allSources ? null : activeHost,
                nsfwHidden: nsfwHidden,
                query: _search.text,
                sort: _sort,
              )
              .where(
                (record) =>
                    widget.multimediaTab == null ||
                    (!postIsProhibited(host: record.host, post: record.post) &&
                        record.post.type ==
                            (widget.multimediaTab == 0
                                ? PostType.audio
                                : PostType.video)),
              )
              .toList();
          return TileLayout(
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.tr(
                            'Posts saved locally in FluffyHoofs — the local alternative to liking on the source.',
                          ),
                        ),
                        SizedBox(height: 12),
                        TextField(
                          controller: _search,
                          decoration: InputDecoration(
                            prefixIcon: Icon(Icons.search),
                            hintText: context.tr(
                              'Search title, artist, tag or source',
                            ),
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                        SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (!widget.embeddedAllSources)
                              SegmentedButton<bool>(
                                segments: [
                                  ButtonSegment(
                                    value: false,
                                    label: Text(context.tr('This source')),
                                  ),
                                  ButtonSegment(
                                    value: true,
                                    label: Text(context.tr('All sources')),
                                  ),
                                ],
                                selected: {_allSources},
                                onSelectionChanged: (selection) => setState(
                                  () => _allSources = selection.first,
                                ),
                              ),
                            SegmentedButton<LocalBookmarkSort>(
                              segments: [
                                ButtonSegment(
                                  value: LocalBookmarkSort.newest,
                                  label: Text(context.tr('Newest')),
                                ),
                                ButtonSegment(
                                  value: LocalBookmarkSort.oldest,
                                  label: Text(context.tr('Oldest')),
                                ),
                                ButtonSegment(
                                  value: LocalBookmarkSort.artist,
                                  label: Text(context.tr('Artist')),
                                ),
                              ],
                              selected: {_sort},
                              onSelectionChanged: (selection) =>
                                  setState(() => _sort = selection.first),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                if (records.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          context.tr(
                            'No bookmarks\n\nTap the bookmark icon on any post to save it here locally.',
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.all(8),
                    sliver: Builder(
                      builder: (context) => SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: TileLayout.of(context).crossAxisCount,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          childAspectRatio: 0.72,
                        ),
                        itemCount: records.length,
                        itemBuilder: (context, index) =>
                            _BookmarkTile(record: records[index]),
                      ),
                    ),
                  ),
                if (!widget.embeddedAllSources)
                  const SliverToBoxAdapter(child: _LegacyTagBookmarks()),
              ],
            ),
          );
        },
      ),
    );
    if (widget.embeddedAllSources) return body;
    return RouterDrawerEntry<FollowsBookmarkPage>(
      child: AdaptiveScaffold(
        appBar: DefaultAppBar(title: Text(context.tr('Bookmarks'))),
        drawer: routerDrawerFor(context),
        floatingActionButton: FloatingActionButton(
          tooltip: context.tr('Bookmark a post by URL'),
          onPressed: _addByUrl,
          child: const Icon(Icons.add),
        ),
        body: body,
      ),
    );
  }
}

class _BookmarkTile extends StatelessWidget {
  const _BookmarkTile({required this.record});

  final LocalPostBookmark record;

  @override
  Widget build(BuildContext context) {
    final Post post = record.post;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: PostImageTile(
              post: post,
              onTap: () => pushResolvedPostDetail(context, post),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 4, 6),
            child: Row(
              children: [
                SiteFavicon(url: 'https://${record.host}', size: 16),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        record.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        [
                          if (record.artist != null) record.artist!,
                          record.host,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                LocalBookmarkButton(
                  post: post,
                  host: record.host,
                  compact: true,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Pre-§323 tag bookmarks, kept visible and movable instead
/// of silently dropped or turned into fake posts.
class _LegacyTagBookmarks extends StatelessWidget {
  const _LegacyTagBookmarks();

  @override
  Widget build(BuildContext context) {
    final Client client = context.watch<Client>();
    final query = client.follows.useAll(
      query: const FollowParams(types: [FollowType.bookmark]).toQuery(),
    );
    return QueryBuilder(
      query: query,
      builder: (context, state) {
        final List<Follow> legacy = state.data ?? const [];
        if (legacy.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.tr('Saved tags (before post bookmarks)'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(
                context.tr(
                  'These are tag saves, not posts. Move them to Subscriptions to keep them with your local tags/pools/artists.',
                ),
              ),
              for (final Follow follow in legacy)
                ListTile(
                  leading: const Icon(Icons.turned_in),
                  title: Text(follow.title ?? follow.tags),
                  subtitle: Text(follow.tags),
                  trailing: Wrap(
                    children: [
                      TextButton(
                        onPressed: () async {
                          await client.follows.update(
                            id: follow.id,
                            type: FollowType.update,
                          );
                          query.invalidate();
                        },
                        child: Text(context.tr('Move to Subscriptions')),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline),
                        tooltip: context.tr('Delete saved tag'),
                        onPressed: () async {
                          await client.follows.delete(follow.id);
                          query.invalidate();
                        },
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
