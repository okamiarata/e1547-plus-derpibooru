import 'package:e1547/client/client.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/post_link.dart';
import 'package:e1547/studio/data/tag_sync.dart';
import 'package:e1547/studio/widget/element_tile.dart';
import 'package:e1547/studio/widget/inline_links.dart';
import 'package:e1547/studio/widget/references.dart';
import 'package:flutter/material.dart';

/// §323: Bookmarks are posts saved locally in FluffyHoofs — the
/// local alternative to the source's like. Not Subscriptions
/// (local tags/pools/artists) and not Follow/like synced with
/// the source. Old tag bookmarks (FollowType.bookmark) are
/// kept at the bottom with a move-to-Subscriptions action;
/// they are never converted into fake posts.

/// §499: a bookmark stored with no image URL at all (e621
/// 6931045: hidden file on the saving fetch) painted black
/// in the grid and in detail forever. Refetch it once from
/// its exact source account (never the active one when it
/// differs) and replace the stored copy; a still-hidden
/// file keeps the honest placeholder icon.
bool bookmarkPostMissingImage(Post post) =>
    post.ext != 'txt' &&
    post.file == null &&
    post.sample == null &&
    post.preview == null;

Future<Post> repairBookmarkPost(
  BuildContext context,
  LocalPostBookmark record,
) async {
  if (!bookmarkPostMissingImage(record.post)) return record.post;
  try {
    final Client? active = context.read<Client?>();
    final Client? exact =
        active != null &&
            LocalPostBookmarks.normalizeHost(active.identity.host) ==
                record.host
        ? active
        : await exactSourceClientOverride(context, record.host);
    Post? fetched;
    if (exact != null) {
      fetched = await exact.posts.get(id: record.post.id);
    } else if (record.url.isNotEmpty) {
      final PublicationLinkResolution resolution = await resolvePublicationLink(
        record.url,
      );
      if (resolution is PublicationLinkResolved) fetched = resolution.post;
    }
    if (fetched != null && !bookmarkPostMissingImage(fetched)) {
      await LocalPostBookmarks.instance.replacePost(record, fetched);
      return fetched;
    }
  } on Object {
    // Offline/hidden: the stored copy and its placeholder stay.
  }
  return record.post;
}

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

  final Set<String> _repairTried = {};

  @override
  void initState() {
    super.initState();
    LocalPostBookmarks.instance.load().then((_) {
      if (!mounted) return;
      for (final LocalPostBookmark record in LocalPostBookmarks.instance.all) {
        if (bookmarkPostMissingImage(record.post) &&
            _repairTried.add(record.key)) {
          repairBookmarkPost(context, record);
        }
      }
    });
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
          postFailureSnackBar(
            context,
            url: url,
            message: 'Could not load that post: $message',
          ),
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
                        // §520: category rows span the full
                        // width in equal parts (like §450
                        // Pools/My Pools and §466), never a
                        // Wrap hugging the left edge.
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!widget.embeddedAllSources) ...[
                              SegmentedButton<bool>(
                                showSelectedIcon: false,
                                expandedInsets: EdgeInsets.zero,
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
                              const SizedBox(height: 8),
                            ],
                            SegmentedButton<LocalBookmarkSort>(
                              showSelectedIcon: false,
                              expandedInsets: EdgeInsets.zero,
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

class _BookmarkTile extends StatefulWidget {
  const _BookmarkTile({required this.record});

  final LocalPostBookmark record;

  @override
  State<_BookmarkTile> createState() => _BookmarkTileState();
}

class _BookmarkTileState extends State<_BookmarkTile> {
  Client? _exactClient;

  @override
  void initState() {
    super.initState();
    // §638: the like bubble acts on the bookmark's exact
    // source account, resolved once (never the active one
    // when it differs).
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final Client? exact = await exactSourceClient(
        context,
        widget.record.host,
      );
      if (mounted && exact != null) setState(() => _exactClient = exact);
    });
  }

  @override
  Widget build(BuildContext context) {
    final LocalPostBookmark record = widget.record;
    final Post post = record.post;
    // §498: bookmarks wear the agreed post design
    // (ElementTile): cover fills the tile, title/artist/host
    // on the semi-transparent strip, bookmark toggle in the
    // strip — never a solid info block under the cover.
    return ElementTile(
      cover: PostImageTile(
        post: post,
        showActions: _exactClient != null,
        actionClient: _exactClient,
        actionsBookmark: false,
        actionsStrip: false,
        onTap: () => _open(context),
      ),
      title: record.title,
      subtitle: [
        if (record.artist != null) record.artist!,
        record.host,
      ].join(' · '),
      sectionIcon: Icons.bookmark,
      sourceIcon: SiteFavicon(url: 'https://${record.host}', size: 18),
      menuWidget: IconTheme(
        data: const IconThemeData(color: Colors.white),
        child: LocalBookmarkButton(
          post: post,
          host: record.host,
          compact: true,
        ),
      ),
      onTap: () => _open(context),
    );
  }

  Future<void> _open(BuildContext context) async {
    final Post repaired = await repairBookmarkPost(context, widget.record);
    if (!context.mounted) return;
    final Client? override = await exactSourceClientOverride(
      context,
      widget.record.host,
    );
    if (!context.mounted) return;
    pushResolvedPostDetail(context, repaired, clientOverride: override);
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
