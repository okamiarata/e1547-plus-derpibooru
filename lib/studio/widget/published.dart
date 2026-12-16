import 'dart:io';

import 'package:dio/dio.dart';

import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/traits/traits.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

/// Which mark a published-works page shows: all, one built-in or
/// user-created category, or uncategorized.
class PublishedWorkFilter {
  const PublishedWorkFilter._(
    this.label, {
    this.kind,
    this.isUncategorized = false,
  });

  static const PublishedWorkFilter all = PublishedWorkFilter._('All');
  static const PublishedWorkFilter commission = PublishedWorkFilter._(
    'Commissions',
    kind: PublishedWorkKind.commission,
  );
  static const PublishedWorkFilter artwork = PublishedWorkFilter._(
    'Artworks',
    kind: PublishedWorkKind.artwork,
  );
  static const PublishedWorkFilter artTrade = PublishedWorkFilter._(
    'Art Trades',
    kind: PublishedWorkKind.artTrade,
  );
  static const PublishedWorkFilter fanArt = PublishedWorkFilter._(
    'Fan Arts',
    kind: PublishedWorkKind.fanArt,
  );
  static const PublishedWorkFilter ych = PublishedWorkFilter._(
    'YCH',
    kind: PublishedWorkKind.ych,
  );
  static const PublishedWorkFilter musicVideo = PublishedWorkFilter._(
    'Music / Video',
    kind: PublishedWorkKind.musicVideo,
  );
  static const PublishedWorkFilter writing = PublishedWorkFilter._(
    'Writing',
    kind: PublishedWorkKind.writing,
  );
  static const PublishedWorkFilter crafting = PublishedWorkFilter._(
    'Crafting',
    kind: PublishedWorkKind.crafting,
  );
  static const PublishedWorkFilter photography = PublishedWorkFilter._(
    'Photography',
    kind: PublishedWorkKind.photography,
  );
  static const PublishedWorkFilter mixedMediaOthers = PublishedWorkFilter._(
    'Mixed Media / Others',
    kind: PublishedWorkKind.mixedMediaOthers,
  );
  static const PublishedWorkFilter uncategorized = PublishedWorkFilter._(
    'Uncategorized',
    isUncategorized: true,
  );

  static const List<PublishedWorkFilter> values = [
    all,
    commission,
    artwork,
    artTrade,
    fanArt,
    ych,
    musicVideo,
    writing,
    crafting,
    photography,
    mixedMediaOthers,
    uncategorized,
  ];

  final String label;
  final PublishedWorkKind? kind;
  final bool isUncategorized;

  static PublishedWorkFilter fromKind(PublishedWorkKind kind) => switch (kind) {
    PublishedWorkKind.commission => commission,
    PublishedWorkKind.artwork => artwork,
    PublishedWorkKind.artTrade => artTrade,
    PublishedWorkKind.fanArt => fanArt,
    PublishedWorkKind.ych => ych,
    PublishedWorkKind.musicVideo => musicVideo,
    PublishedWorkKind.writing => writing,
    PublishedWorkKind.crafting => crafting,
    PublishedWorkKind.photography => photography,
    PublishedWorkKind.mixedMediaOthers => mixedMediaOthers,
    _ => PublishedWorkFilter._(kind.label, kind: kind),
  };

  bool matchesPost(PublishedWorkKind? mark) =>
      isUncategorized ? mark == null : kind == null || mark == kind;

  bool matchesManual(PublishedWorkKind entryKind) =>
      !isUncategorized && (kind == null || entryKind == kind);

  @override
  bool operator ==(Object other) =>
      other is PublishedWorkFilter &&
      other.kind == kind &&
      other.isUncategorized == isUncategorized;

  @override
  int get hashCode => Object.hash(kind, isUncategorized);
}

/// The search tags listing [username]'s own uploads on [host]:
/// `user:<username>` on Danbooru-family hosts (e621 answers
/// nothing to `uploader:` there), `uploader:<username>` everywhere
/// else, newest first.
String publishedWorksSearchTags({
  required String host,
  required String username,
}) =>
    // order:id_desc is Danbooru syntax only: Philomena answers
    // total 0 to it (verified live on Derpibooru 2026-12-06:
    // uploader:okamiarata = 11, with order:id_desc = 0) and
    // FurAffinity's adapter chokes on the token. Every other
    // source already lists newest first.
    isDanbooruUploadHost(host)
    ? '${uploaderSearchTag(host, username)} order:id_desc'
    : uploaderSearchTag(host, username);

/// How the elements of a published section are arranged
/// (§148): by date, newest first (the default, as the
/// sources list them), or by name A–Z.
enum PublishedSort { date, name }

/// Sort by date or name as a dropdown on a top-bar button
/// (§158, Okami 2026-12-12), like the reading-mode book
/// button — not a segmented row above the categories. The
/// active order is checked.
class PublishedSortMenuButton extends StatelessWidget {
  const PublishedSortMenuButton({
    super.key,
    required this.sort,
    required this.onChanged,
  });

  final PublishedSort sort;
  final ValueChanged<PublishedSort> onChanged;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<PublishedSort>(
      tooltip: context.tr('Sort'),
      icon: const Icon(Icons.sort),
      initialValue: sort,
      onSelected: onChanged,
      itemBuilder: (context) => [
        for (final (PublishedSort value, String label, IconData icon) in const [
          (PublishedSort.date, 'Sort: Date', Icons.calendar_month),
          (PublishedSort.name, 'Sort: Name', Icons.sort_by_alpha),
        ])
          CheckedPopupMenuItem<PublishedSort>(
            value: value,
            checked: value == sort,
            child: Row(
              children: [Icon(icon), const SizedBox(width: 12), Text(label)],
            ),
          ),
      ],
    );
  }
}

/// The work name shown on a source tile (§148), like a
/// manual work's title: the first line of its description,
/// or the `Post #id on host` fallback.
String publishedPostTitle(Post post, String host) =>
    manualTitleFromDescription(post.description, host: host, postId: post.id);

/// `yyyy-MM-dd` in local time, or empty for the epoch
/// placeholder some list adapters carry (FurAffinity).
String publishedDateLabel(DateTime? date) {
  if (date == null || date.millisecondsSinceEpoch == 0) return '';
  final DateTime local = date.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)}';
}

/// [posts] arranged by [sort] (§148), stable for ties: date
/// is newest first, name is the tile title A–Z
/// (case-insensitive), then newest first.
List<Post> sortPublishedPosts(
  List<Post> posts,
  PublishedSort sort,
  String host, {
  Map<int, String> titles = const {},
}) {
  String titleOf(Post post) =>
      titles[post.id] ?? publishedPostTitle(post, host);
  final List<(int, Post)> indexed = [
    for (int i = 0; i < posts.length; i++) (i, posts[i]),
  ];
  indexed.sort((a, b) {
    if (sort == PublishedSort.name) {
      final int byName = titleOf(
        a.$2,
      ).toLowerCase().compareTo(titleOf(b.$2).toLowerCase());
      if (byName != 0) return byName;
    }
    final int byDate = b.$2.createdAt.compareTo(a.$2.createdAt);
    return byDate != 0 ? byDate : a.$1.compareTo(b.$1);
  });
  return [for (final (_, Post post) in indexed) post];
}

/// Manual works arranged by [sort] (§148): date is the
/// upload date (or when it was added) newest first, name is
/// the title A–Z (case-insensitive), then newest first.
List<ManualPublishedWork> sortManualPublished(
  List<ManualPublishedWork> entries,
  PublishedSort sort,
) {
  DateTime dateOf(ManualPublishedWork entry) =>
      entry.uploadDate ?? entry.createdAt;
  final List<(int, ManualPublishedWork)> indexed = [
    for (int i = 0; i < entries.length; i++) (i, entries[i]),
  ];
  indexed.sort((a, b) {
    if (sort == PublishedSort.name) {
      final int byName = a.$2.title.toLowerCase().compareTo(
        b.$2.title.toLowerCase(),
      );
      if (byName != 0) return byName;
    }
    final int byDate = dateOf(b.$2).compareTo(dateOf(a.$2));
    return byDate != 0 ? byDate : a.$1.compareTo(b.$1);
  });
  return [for (final (_, ManualPublishedWork entry) in indexed) entry];
}

/// Whether [host] is a source the published-works pages can list
/// uploads from: Philomena, the Danbooru family, FurAffinity,
/// Bluesky (the signed-in or guest author feed).
bool isPublishedWorksHost(String host) =>
    isPhilomenaHost(host) ||
    isDanbooruUploadHost(host) ||
    isFurAffinityHost(host) ||
    isBlueskyHost(host) ||
    isPixivHost(host) ||
    isRedditHost(host) ||
    isAnthroArtHost(host) ||
    isFursuitDbHost(host) ||
    isReadOnlyCustomHostGalleryHost(host) ||
    isWildDreamHost(host) ||
    isSoFurryHost(host);

/// Canonical host key for published marks/manual resolution:
/// identity hosts may carry `www.` (Pixiv's preset does), while
/// publication-link parsers return the bare host.
String publishedHostKey(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first;
  }
  for (final String prefix in const ['www.', 'old.', 'm.', 'np.', 'sh.']) {
    if (name.startsWith(prefix)) {
      name = name.substring(prefix.length);
      break;
    }
  }
  return name;
}

/// Whether a manual entry already represents this source post
/// on the page (§140): sending a post that was already in
/// Artworks to a folder used to re-import it as a manual copy,
/// so the same work showed in Manual and again under its
/// source. The manual entry (the folder item) wins and the
/// source tile is not shown twice. On a kind page only a
/// manual entry of that kind dedupes; in All, any kind does.
bool publishedManualDuplicatesSourcePost({
  required List<ManualPublishedWork> manual,
  required String host,
  required int postId,
  required PublishedWorkKind? kind,
}) => manual.any(
  (entry) =>
      entry.postId == postId &&
      publishedHostKey(entry.host) == publishedHostKey(host) &&
      (kind == null || entry.kind == kind),
);

/// The badge icon for a mark: an outlined bookmark when unmarked,
/// a handshake for a commission, a palette for an artwork, a swap
/// for an art trade, a heart for a fan art.
IconData publishedWorkKindIcon(PublishedWorkKind? kind) => switch (kind) {
  null => Icons.bookmark_border,
  PublishedWorkKind.commission => Icons.handshake,
  PublishedWorkKind.artwork => Icons.palette,
  PublishedWorkKind.artTrade => Icons.swap_horiz,
  PublishedWorkKind.fanArt => Icons.favorite,
  PublishedWorkKind.ych => Icons.auto_awesome,
  PublishedWorkKind.musicVideo => Icons.library_music,
  PublishedWorkKind.writing => Icons.menu_book,
  PublishedWorkKind.crafting => Icons.handyman,
  PublishedWorkKind.photography => Icons.photo_camera,
  PublishedWorkKind.mixedMediaOthers => Icons.category,
  _ => customCategoryIconData(kind.custom?.iconName),
};

/// One identity's uploads plus the manual entries, as loaded by
/// [PublishedWorksPage]. The marks carry the full row (kind +
/// NSFW flag), so the grid can show the effective NSFW state
/// without a second query.
typedef _PublishedWorksData = ({
  List<Identity> sections,
  Map<String, Map<int, PublishedWorkMark>> marks,
  Map<String, Map<int, String>> titles,
  List<ManualPublishedWork> manual,
});

/// Builds a [Client] (plus its per-identity [TraitsClient]) for an
/// identity other than the active one, so one page can list uploads
/// from every configured source. The caller owns both and must
/// dispose them. Rotated Philomena session cookies are persisted
/// back onto that identity, never onto the active one.
Future<(TraitsClient traits, Client client)> createClientForIdentity({
  required Identity identity,
  required AppStorage storage,
  required ClientFactory factory,
  required IdentityClient identities,
}) async {
  final TraitsClient traits = TraitsClient(
    database: storage.sqlite,
    onCreate: (int id) async {
      final Identity? found = await identities.getOrNull(id);
      if (found == null) return null;
      return factory.createDefaultTraits(found);
    },
  );
  try {
    await traits.activate(identity.id);
    final Client client = factory.create(
      ClientConfig(
        identity: identity,
        traits: traits.notifier,
        storage: storage,
        onHeadersChanged: (Map<String, String> headers) async {
          final Identity? current = await identities.getOrNull(identity.id);
          if (current != null) {
            await identities.replace(current.copyWith(headers: headers));
          }
        },
      ),
    );
    return (traits, client);
  } catch (_) {
    traits.dispose();
    rethrow;
  }
}

/// The Commissions page (`kind: commission`), the Artworks page
/// (`kind: artwork`), the Art Trades page (`kind: artTrade`), the
/// Fan Arts page (`kind: fanArt`) and the YCH page (`kind: ych`):
/// the user's own published
/// posts on every configured source, each with a local mark, plus
/// manually added works.
///
/// Manually added works come FIRST (Okami's rule, 2026-12-05):
/// the Manual section sits at the top of the page, above every
/// source section, so hand-added works are never buried under
/// the detected uploads. Within the Manual section the entries
/// stay newest first (`allManualPublished` orders by created_at
/// DESC).
///
/// Every source identity that has a username and a supported host
/// (Philomena / Danbooru family / FurAffinity) gets its own
/// section with its own client, so each section runs its own
/// uploader search (`user:` on e621-family hosts, `uploader:`
/// everywhere else). Identities without a username, or on other
/// hosts, are skipped. The page is scoped to its own kind — there
/// are no kind chips, the drawer entry that opened the page is the
/// kind picker — and the medium chips apply across all sections.
/// The mark lives only in the local database
/// (`studio_published_table`): tap a tile's badge and pick a
/// category from the menu (Uncategorized / Commission / Artwork /
/// Art Trade / Fan Art / YCH), or flip the NSFW row there — the flag is
/// stored on the mark (or on the manual row) and does not change
/// the category. The loaded posts are filtered by the page's kind
/// mark (client-side, over the pages already loaded). The
/// medium chips filter the loaded posts and manual entries by
/// their stored medium (`studioMediumMatches` — unset works show
/// under All only); the medium of a marked post or a manual entry
/// is set from the same badge menu (Medio section — Sin definir
/// clears it back to unset), and of a new manual entry in the add
/// dialog.
///
/// NSFW: a detected post is NSFW when its stored mark says so,
/// otherwise when its rating is questionable or explicit (see
/// [effectivePublishedNsfw]); a manual entry is NSFW only when
/// its own flag says so. When Settings' `hideNsfwPublished` is
/// on, NSFW works disappear from every section and from the
/// manual group, on all five pages — creator mode doubles as a
/// portable portfolio to show clients.
///
/// The "Manual" section lists works added by hand (by post URL or
/// by file, via the + button); those carry their kind on the row
/// itself, so the same badge menu re-categorizes them (no Uncategorized
/// option — a manual entry always has a kind) and the delete
/// button removes the row and its local file.
class PublishedWorksPage extends StatefulWidget {
  const PublishedWorksPage({super.key, this.kind, this.autoAdd = false});

  /// Null = the Creator All section (Okami 2026-12-12):
  /// every work of Commissions, Artworks, YCH, Fan Arts,
  /// Comics and Art Trades (custom work categories too),
  /// manual first, then each Gallery source's profile
  /// uploads with their assigned section or "Unmarked".
  final PublishedWorkKind? kind;

  /// Open the manual add/import dialog on arrival (Creator Home).
  final bool autoAdd;

  @override
  State<PublishedWorksPage> createState() => _PublishedWorksPageState();
}

class _PublishedWorksPageState extends State<PublishedWorksPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  /// The page is scoped to its kind by the drawer entry that
  /// opened it, so there are no kind chips: the filter is always
  /// the page's own kind (the drawer is the kind picker).
  PublishedWorkFilter get _filter => widget.kind == null
      ? PublishedWorkFilter.all
      : PublishedWorkFilter.fromKind(widget.kind!);

  /// Medium chip filter (null = All); applies across all
  /// sections and to the manual group, like [_filter].
  StudioMedium? _mediumFilter;

  /// Element order in every section (§148): date (newest
  /// first) or name (A–Z), manual and source alike.
  PublishedSort _sort = PublishedSort.date;

  late Future<_PublishedWorksData> _dataFuture = _loadData();

  Future<_PublishedWorksData> _loadData() async {
    final List<Identity> identities = await context
        .read<IdentityClient>()
        .all();
    final List<Identity> sections = identities
        .where(
          (identity) =>
              identity.username != null && isPublishedWorksHost(identity.host),
        )
        .toList();
    final Map<String, Map<int, PublishedWorkMark>> marks = {};
    final Map<String, Map<int, String>> titles = {};
    for (final Identity identity in sections) {
      final String host = publishedHostKey(identity.host);
      marks[host] = await _repository.allMarkDetails(host);
      titles[host] = await _repository.allPublishedTitles(host);
    }
    final List<ManualPublishedWork> manual = await _repository
        .allManualPublished();
    return (sections: sections, marks: marks, titles: titles, manual: manual);
  }

  @override
  void initState() {
    super.initState();
    StudioRepository.version.addListener(_refreshData);
    if (widget.autoAdd) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showAddDialog();
      });
    }
  }

  @override
  void dispose() {
    StudioRepository.version.removeListener(_refreshData);
    super.dispose();
  }

  void _refreshData() {
    if (!mounted) return;
    // Block body, not an arrow: `() => _dataFuture = _loadData()`
    // returns the Future and trips setState's assertion.
    setState(() {
      _dataFuture = _loadData();
    });
  }

  Future<void> _setMark(
    BuildContext context,
    String host,
    Post post,
    PublishedWorkKind? kind,
  ) async {
    if (kind == null) {
      await _repository.clearMark(host, post.id);
      await SectionFoldersStore.removePublishedItem(
        publishedPostFolderItemId(host, post.id),
        exceptSection: '',
      );
    } else {
      await _repository.setMark(host, post.id, kind);
      // Recategorizing drops the filing of the previous
      // section (§148, like a manual work §147); re-picking
      // the same category keeps its folder.
      final String itemId = publishedPostFolderItemId(host, post.id);
      await SectionFoldersStore.removePublishedItem(
        itemId,
        exceptSection: publishedFolderSection(kind),
      );
      // In Creator All, choosing a category also opens that
      // category's folder menu (§140); Root/cancel/no folders
      // sends it to the section normally.
      if (widget.kind == null && context.mounted) {
        await chooseImportFolder(
          context,
          section: publishedFolderSection(kind),
          label: kind.label,
          itemId: itemId,
          moveExisting: true,
        );
      }
    }
    _refreshData();
  }

  /// Flips a marked post's stored NSFW flag without touching its
  /// kind. Only ever called for a marked post (the menu disables
  /// the NSFW row for unmarked ones — see [_MarkBadge]).

  Future<void> _toggleMarkNsfw(String host, Post post) async {
    final PublishedWorkMark? mark = await _repository.getMark(host, post.id);
    if (mark == null) return;
    await _repository.setMarkNsfw(host, post.id, !mark.nsfw);
    _refreshData();
  }

  /// Sets a marked post's stored medium without touching its
  /// kind or NSFW flag; null clears it back to unset. Only ever
  /// called for a marked post (the menu disables the Medio rows
  /// for unmarked ones — see [_MarkBadge]).
  Future<void> _setMarkMedium(
    String host,
    Post post,
    StudioMedium? medium,
  ) async {
    await _repository.setMarkMedium(host, post.id, medium);
    _refreshData();
  }

  /// Local rename of a source work (§148): stored in the
  /// app only, the source post is never touched. Null/empty
  /// restores the imported name.
  Future<void> _renamePost(String host, Post post, String? title) async {
    await _repository.setPublishedTitle(host, post.id, title);
    _refreshData();
  }

  /// Resolves a post's title and thumbnail through the client of
  /// the identity on [host], when one is configured; `null` when
  /// no identity on that host exists (the caller then stores the
  /// fallback title and no thumbnail) or the fetch fails.
  Future<({String title, String? thumbnailUrl})?> _resolveManualPost(
    String host,
    int postId,
  ) async {
    final _PublishedWorksData data = await _dataFuture;
    Identity? identity;
    for (final Identity candidate in data.sections) {
      if (publishedHostKey(candidate.host) == publishedHostKey(host)) {
        identity = candidate;
        break;
      }
    }
    if (identity == null || !mounted) return null;
    final (TraitsClient traits, Client client) = await createClientForIdentity(
      identity: identity,
      storage: context.read<AppStorage>(),
      factory: context.read<ClientFactory>(),
      identities: context.read<IdentityClient>(),
    );
    try {
      final Post post = await client.posts.get(id: postId);
      return (
        title: manualTitleFromDescription(
          post.description,
          host: host,
          postId: postId,
        ),
        thumbnailUrl: manualPostThumbnailUrl(post),
      );
    } on Object {
      return null;
    } finally {
      client.dispose();
      traits.dispose();
    }
  }

  Future<void> _showAddDialog() async {
    // The dialog only collects the source (a post URL, a direct
    // image URL, or a stored file): the full metadata editor
    // opens next, and the entry is saved from there.
    final ManualWorkPendingSource? source =
        await showDialog<ManualWorkPendingSource>(
          context: context,
          builder: (context) => AddManualDialog(
            initialKind: widget.kind ?? PublishedWorkKind.artwork,
            repository: _repository,
            resolvePost: _resolveManualPost,
          ),
        );
    if (source == null || !mounted) return;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (context) => ManualWorkEditorPage(
          repository: _repository,
          comicLinkOptions: creatorComicLinkCallbacks(_repository).options,
          onComicLinkSaved: creatorComicLinkCallbacks(_repository).apply,
          source: source,
          initialKind: widget.kind ?? PublishedWorkKind.artwork,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final String title = switch (widget.kind) {
      null => 'All',
      PublishedWorkKind.commission => 'Commissions',
      PublishedWorkKind.artwork => 'Artworks',
      PublishedWorkKind.artTrade => 'Art Trades',
      PublishedWorkKind.fanArt => 'Fan Arts',
      PublishedWorkKind.ych => 'YCH',
      _ => widget.kind!.label,
    };
    return AdaptiveScaffold(
      appBar: DefaultAppBar(
        title: Text(title),
        actions: [
          PublishedSortMenuButton(
            sort: _sort,
            onChanged: (value) => setState(() => _sort = value),
          ),
          if (widget.kind != null)
            SectionFoldersButton(
              section: publishedFolderSection(widget.kind!),
              label: title,
            ),
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: context.tr('Add manually'),
            onPressed: _showAddDialog,
          ),
        ],
      ),
      drawer: routerDrawerFor(context),
      // §303 (Okami 2026-12-13, captura Commissions): Creator
      // sections were missing the FAB + that Creator Home has;
      // the appbar + alone was not enough. Same add dialog.
      floatingActionButton: FloatingActionButton(
        onPressed: _showAddDialog,
        tooltip: widget.kind == null ? 'Add manually' : 'Add to $title',
        child: const Icon(Icons.add),
      ),
      // The NSFW switch lives in Settings, not on the page: when
      // it is on, NSFW-flagged works disappear from every section
      // and from the manual group, on all four pages.
      body: ValueListenableBuilder<bool>(
        valueListenable: context.read<Settings>().hideNsfwPublished,
        builder: (context, hideNsfw, _) => FutureBuilder<_PublishedWorksData>(
          future: _dataFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: HexagonalLoadingIndicator());
            }
            if (snapshot.hasError || !snapshot.hasData) {
              return Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Text(
                    context.tr('Failed to load published works'),
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }
            final _PublishedWorksData data = snapshot.data!;
            final List<ManualPublishedWork> manual = sortManualPublished(
              data.manual
                  .where(
                    (entry) =>
                        _filter.matchesManual(entry.kind) &&
                        studioMediumMatches(_mediumFilter, entry.medium) &&
                        publishedWorkShown(
                          hideNsfw: hideNsfw,
                          isNsfw: entry.nsfw,
                        ),
                  )
                  .toList(),
              _sort,
            );
            if (data.sections.isEmpty && data.manual.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.person_off, size: 48),
                      const SizedBox(height: 16),
                      Text(
                        context.tr('Sign in to see your published works'),
                        style: TextStyle(fontSize: 20),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        context.tr(
                          'This page lists the posts you uploaded on your sources — it needs an account with a username. You can also add works by hand.',
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _showAddDialog,
                        icon: const Icon(Icons.add),
                        label: Text(context.tr('Add manually')),
                      ),
                    ],
                  ),
                ),
              );
            }
            return LimitedWidthLayout(
              child: ListenableBuilder(
                listenable: context.watch<Settings>().tileSize,
                builder: (context, child) => TileLayout(
                  tileSize: context.watch<Settings>().tileSize.value,
                  child: CustomScrollView(
                    primary: true,
                    slivers: [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Medium categories are the primary
                              // row (§158): segmented style like
                              // the other category rows, now that
                              // Sort lives in the top bar.
                              CategorySegmentedButton<StudioMedium?>(
                                segments: [
                                  (
                                    value: null,
                                    label: context.tr('All media'),
                                    icon: Icons.select_all,
                                  ),
                                  for (final StudioMedium medium
                                      in StudioMedium.values)
                                    (
                                      value: medium,
                                      label: medium.label,
                                      icon: switch (medium) {
                                        StudioMedium.digital => Icons.devices,
                                        StudioMedium.traditional => Icons.brush,
                                        StudioMedium.mixed => Icons.layers,
                                      },
                                    ),
                                ],
                                selected: _mediumFilter,
                                onChanged: (value) =>
                                    setState(() => _mediumFilter = value),
                              ),
                            ],
                          ),
                        ),
                      ),
                      // Manual works first (Okami's rule,
                      // 2026-12-05): the hand-added section sits
                      // above every source section, never below
                      // the detected uploads.
                      if (widget.kind != null)
                        SliverToBoxAdapter(
                          child: SectionFoldersStrip(
                            section: publishedFolderSection(widget.kind!),
                            label: title,
                          ),
                        )
                      else
                        // All (§140): folders visible on entry,
                        // one strip per category that has any.
                        for (final PublishedWorkKind kind
                            in <PublishedWorkKind>[
                              ...PublishedWorkKind.values,
                              for (final CustomCategoryDefinition definition
                                  in storedCustomCategories(
                                    context,
                                    creator: true,
                                  ))
                                PublishedWorkKind.custom(definition),
                            ])
                          SliverToBoxAdapter(
                            child: SectionFoldersStrip(
                              section: publishedFolderSection(kind),
                              label: kind.label,
                              hideWhenEmpty: true,
                            ),
                          ),
                      if (manual.isNotEmpty)
                        _ManualSection(
                          entries: manual,
                          repository: _repository,
                          askFolderOnCategorize: widget.kind == null,
                        ),
                      if (widget.kind == null) const _AllComicsSection(),
                      for (final Identity identity in data.sections)
                        _SourceSection(
                          key: ValueKey(identity.id),
                          identity: identity,
                          filter: _filter,
                          mediumFilter: _mediumFilter,
                          sort: _sort,
                          hideNsfw: hideNsfw,
                          marks:
                              data.marks[publishedHostKey(identity.host)] ?? {},
                          titles:
                              data.titles[publishedHostKey(identity.host)] ??
                              {},
                          manual: data.manual,
                          onMark: (post, kind) => _setMark(
                            context,
                            publishedHostKey(identity.host),
                            post,
                            kind,
                          ),
                          onToggleNsfw: (post) => _toggleMarkNsfw(
                            publishedHostKey(identity.host),
                            post,
                          ),
                          onMedium: (post, medium) => _setMarkMedium(
                            publishedHostKey(identity.host),
                            post,
                            medium,
                          ),
                          onRename: (post, title) => _renamePost(
                            publishedHostKey(identity.host),
                            post,
                            title,
                          ),
                          showKindLabel: widget.kind == null,
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// One source identity's uploads: a section header plus that
/// identity's own paged uploader search, run through a client
/// built for the identity (see [createClientForIdentity]) so the
/// grid does not depend on which source is active.
///
/// The section's [PostPageQueryBuilder] returns slivers, so the
/// section itself is a sliver inside the page's [CustomScrollView].
class _SourceSection extends StatefulWidget {
  const _SourceSection({
    super.key,
    required this.identity,
    required this.filter,
    required this.mediumFilter,
    required this.sort,
    required this.hideNsfw,
    required this.marks,
    required this.titles,
    required this.manual,
    required this.onMark,
    required this.onToggleNsfw,
    required this.onMedium,
    required this.onRename,
    this.showKindLabel = false,
  });

  final Identity identity;

  final PublishedWorkFilter filter;

  /// Medium chip filter (null = All), from the page.
  final StudioMedium? mediumFilter;

  /// Element order (§148), from the page's sort chips.
  final PublishedSort sort;

  /// Whether NSFW-flagged posts are hidden on this page (from
  /// Settings' `hideNsfwPublished`).
  final bool hideNsfw;

  final Map<int, PublishedWorkMark> marks;

  /// Local rename overrides by post id (§148).
  final Map<int, String> titles;

  /// Manual entries, for deduping source posts they already
  /// represent (§140).
  final List<ManualPublishedWork> manual;

  final void Function(Post post, PublishedWorkKind? kind) onMark;

  final void Function(Post post) onToggleNsfw;

  final void Function(Post post, StudioMedium? medium) onMedium;

  final void Function(Post post, String? title) onRename;

  /// All section: each upload labels its assigned section,
  /// or "Unmarked" until one is picked from the badge menu.
  final bool showKindLabel;

  @override
  State<_SourceSection> createState() => _SourceSectionState();
}

class _SourceSectionState extends State<_SourceSection> {
  late final Future<(TraitsClient, Client)> _clientFuture = _createClient();

  TraitsClient? _traits;

  Client? _client;

  /// Uploads were detected for this source earlier this
  /// session, so a later real failure stays visible instead
  /// of the section silently vanishing (§98).
  bool _sawUploads = false;

  /// Uploads already known *for this page*: All counts any
  /// mark and uploads detected this session; a kind page
  /// (Commissions/Artworks/YCH/Fan Arts/Art Trades/custom)
  /// counts only posts marked for that section — unmarked
  /// uploads never make the source appear there (§98).
  bool get _hasKnownUploads => publishedHasKnownUploads(
    filter: widget.filter,
    marks: widget.marks,
    sawUploads: _sawUploads,
  );

  Future<(TraitsClient, Client)> _createClient() async {
    final (TraitsClient traits, Client client) = await createClientForIdentity(
      identity: widget.identity,
      storage: context.read<AppStorage>(),
      factory: context.read<ClientFactory>(),
      identities: context.read<IdentityClient>(),
    );
    if (!mounted) {
      client.dispose();
      traits.dispose();
    } else {
      _traits = traits;
      _client = client;
    }
    return (traits, client);
  }

  @override
  void dispose() {
    _client?.dispose();
    _traits?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final String host = publishedHostKey(widget.identity.host);
    final String username = widget.identity.username!;
    final Widget header = SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
        child: Text(
          '$host — $username',
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
    );
    return FutureBuilder<(TraitsClient, Client)>(
      future: _clientFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          // No header until uploads are detected (or already
          // known from marks/manual works): a source the user
          // never uploaded to must not appear at all (§98).
          if (!_hasKnownUploads) {
            return const SliverMainAxisGroup(slivers: []);
          }
          return SliverMainAxisGroup(
            slivers: [
              header,
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: HexagonalLoadingIndicator()),
                ),
              ),
            ],
          );
        }
        if (snapshot.hasError || !snapshot.hasData) {
          if (!_hasKnownUploads ||
              (snapshot.error != null &&
                  publishedErrorMeansNoUploads(snapshot.error!))) {
            return const SliverMainAxisGroup(slivers: []);
          }
          return SliverMainAxisGroup(
            slivers: [
              header,
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Text(
                    'Failed to load posts from $host',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ),
            ],
          );
        }
        final Client client = snapshot.data!.$2;
        return Provider<Client>.value(
          value: client,
          child: FilterControllerProvider<PostFilter, Post>(
            create: (_) => PostFilter(client),
            keys: (_) => [client],
            child: ChangeNotifierProvider(
              create: (_) => PostParamsController(
                initial: PostParams(
                  tags: publishedWorksSearchTags(
                    host: host,
                    username: username,
                  ),
                ),
                canSearch: false,
              ),
              child: ChangeNotifierProvider(
                create: (_) => PostDisplayController(),
                child: PostPageQueryBuilder(
                  builder: (context, state, query) {
                    final Map<int, PublishedWorkMark> marks = widget.marks;
                    final PagingState<int, Post> filtered = PagingState(
                      pages: state.paging.pages
                          ?.map(
                            (page) => page
                                .where(
                                  (post) =>
                                      !publishedManualDuplicatesSourcePost(
                                        manual: widget.manual,
                                        host: host,
                                        postId: post.id,
                                        kind: widget.filter.kind,
                                      ) &&
                                      widget.filter.matchesPost(
                                        marks[post.id]?.kind,
                                      ) &&
                                      studioMediumMatches(
                                        widget.mediumFilter,
                                        marks[post.id]?.medium,
                                      ) &&
                                      publishedWorkShown(
                                        hideNsfw: widget.hideNsfw,
                                        isNsfw: effectivePublishedNsfw(
                                          mark: marks[post.id],
                                          rating: post.rating,
                                        ),
                                      ),
                                )
                                .toList(),
                          )
                          .toList(),
                      keys: state.paging.keys,
                      error: state.paging.error,
                      isLoading: state.paging.isLoading,
                      hasNextPage: state.paging.hasNextPage,
                    );
                    // A source with no uploads does not appear
                    // at all (Okami 2026-12-04, sharpened
                    // 2026-12-12 §98 after Artist Alley 404 in
                    // Creator All: he never uploaded there, so
                    // no header, no error, no Try again — the
                    // section only appears once uploads are
                    // detected). "No uploads" is an empty
                    // loaded list or a profile/artist 404.
                    // A real failure (network, session,
                    // browser check) only shows when uploads
                    // are already known for this source —
                    // detected earlier this session or marked
                    // for this section — so failures of sources
                    // with content are not hidden, and
                    // sources without content stay silent.
                    //
                    // Note: `hasNextPage` is deliberately NOT
                    // part of this: it stays true after an
                    // empty first page (cached_query computes
                    // it from the data *before* that page
                    // lands), while the grid never fetches a
                    // next page from an empty list.
                    final List<List<Post>>? rawPages = state.paging.pages;
                    if (rawPages != null &&
                        rawPages.any((page) => page.isNotEmpty)) {
                      _sawUploads = true;
                    }
                    final List<List<Post>>? pages = filtered.pages;
                    final bool visible = publishedSectionVisible(
                      hasVisiblePosts:
                          pages != null && pages.any((page) => page.isNotEmpty),
                      hasKnownUploads: _hasKnownUploads,
                      isLoading: filtered.isLoading,
                      hasLoaded: pages != null,
                      error: filtered.error,
                    );
                    if (!visible) {
                      return const SliverMainAxisGroup(slivers: []);
                    }
                    final Object? sectionError = filtered.error;
                    final bool faSessionError =
                        isFurAffinityHost(widget.identity.host) &&
                        (sectionError is FurAffinityChallengeException ||
                            sectionError is FurAffinitySignedOutException);
                    return SliverMainAxisGroup(
                      slivers: [
                        header,
                        if (faSessionError)
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: FilledButton.icon(
                                  onPressed: () async {
                                    await Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (context) =>
                                            furAffinityWebSessionCapturePage(
                                              context,
                                              widget.identity,
                                            ),
                                      ),
                                    );
                                    query.invalidate();
                                  },
                                  icon: const Icon(Icons.add),
                                  label: Text(
                                    context.tr('Reconnect FurAffinity session'),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        SliverPadding(
                          padding: defaultActionListPadding,
                          sliver: _PublishedGridSliver(
                            state: filtered,
                            fetchNextPage: query.getNextPage,
                            host: host,
                            sort: widget.sort,
                            marks: marks,
                            titles: widget.titles,
                            showKindLabel: widget.showKindLabel,
                            onMark: widget.onMark,
                            onToggleNsfw: widget.onToggleNsfw,
                            onMedium: widget.onMedium,
                            onRename: widget.onRename,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Uploads already known *for this page* (§98): All counts
/// any mark and uploads detected this session; a kind page
/// (Commissions/Artworks/YCH/Fan Arts/Art Trades/custom)
/// counts only posts marked for that section — unmarked
/// uploads never make the source appear there.
bool publishedHasKnownUploads({
  required PublishedWorkFilter filter,
  required Map<int, PublishedWorkMark> marks,
  required bool sawUploads,
}) {
  final PublishedWorkKind? kind = filter.kind;
  if (kind == null) return sawUploads || marks.isNotEmpty;
  return marks.values.any((mark) => mark.kind == kind);
}

/// Whether [error] means "this profile/artist has no uploads
/// here" rather than a real failure: a 404 from the source
/// adapters (Artist Alley / Custom Hosts, anthro.art,
/// Bluesky, SoFurry) or a profile-not-found message. An
/// endpoint 404 ("Api endpoint not found") is a real
/// failure, not an empty profile, so it does not count.
bool publishedErrorMeansNoUploads(Object error) {
  final int? status = switch (error) {
    CustomHostException(:final statusCode) => statusCode,
    AnthroArtException(:final statusCode) => statusCode,
    BlueskyException(:final statusCode) => statusCode,
    SoFurryException(:final statusCode) => statusCode,
    DioException(:final response) => response?.statusCode,
    _ => null,
  };
  final String message = '$error'.toLowerCase();
  if (message.contains('endpoint not found')) return false;
  if (status == 404) return true;
  return message.contains('could not find that post or artist') ||
      message.contains('could not find that post or user') ||
      message.contains('artist not found') ||
      message.contains('user not found') ||
      message.contains('profile not found') ||
      message.contains('account not found') ||
      message.contains('no such user') ||
      message.contains('no such artist');
}

/// Whether one source section of a published-works page
/// (Creator All / Commissions / Artworks / YCH / Fan Arts /
/// Comics / Art Trades / custom) is shown at all (§98):
/// visible posts always show; a no-uploads answer (empty
/// list, profile 404) never does; loading and real
/// failures only show when uploads are already known for
/// the source (detected before, marked, or hand-added).
bool publishedSectionVisible({
  required bool hasVisiblePosts,
  required bool hasKnownUploads,
  required bool isLoading,
  required bool hasLoaded,
  required Object? error,
}) {
  if (hasVisiblePosts) return true;
  if (error != null && publishedErrorMeansNoUploads(error)) {
    return false;
  }
  if (error != null) return hasKnownUploads;
  if (isLoading) return hasKnownUploads;
  if (hasLoaded) return false;
  return hasKnownUploads;
}

/// Readable published-section error: the adapter's own
/// message, never a raw `DioException [unknown]:` dump
/// (phone 2026-12-12, Creator Commissions FurAffinity).
String publishedErrorText(Object error) => switch (error) {
  FurAffinityChallengeException() => furAffinityChallengeHelp,
  FurAffinitySignedOutException() => '$error',
  DioException(:final message) when message != null && message.isNotEmpty =>
    message,
  _ => '$error',
};

/// The user's posts grid, mirroring `PostGridSliver` but with a
/// mark badge and the ⋮ organize menu (§148) on every tile.
class _PublishedGridSliver extends StatelessWidget {
  const _PublishedGridSliver({
    required this.state,
    required this.fetchNextPage,
    required this.host,
    required this.sort,
    required this.marks,
    required this.titles,
    this.showKindLabel = false,
    required this.onMark,
    required this.onToggleNsfw,
    required this.onMedium,
    required this.onRename,
  });

  final PagingState<int, Post> state;

  final VoidCallback fetchNextPage;

  /// Canonical host of this source section, for the folder
  /// item id of its posts (`post:host:id`, §140).
  final String host;

  final PublishedSort sort;

  final Map<int, PublishedWorkMark> marks;

  final Map<int, String> titles;

  final bool showKindLabel;

  final void Function(Post post, PublishedWorkKind? kind) onMark;

  final void Function(Post post) onToggleNsfw;

  final void Function(Post post, StudioMedium? medium) onMedium;

  final void Function(Post post, String? title) onRename;

  @override
  Widget build(BuildContext context) {
    // §148: arrange every loaded post by the chosen sort;
    // the next page, once loaded, joins the same order.
    final List<Post> loaded = [
      for (final List<Post> page in state.pages ?? const <List<Post>>[])
        ...page,
    ];
    final PagingState<int, Post> sorted = loaded.isEmpty
        ? state
        : PagingState(
            pages: [sortPublishedPosts(loaded, sort, host, titles: titles)],
            keys: state.keys?.take(1).toList(),
            error: state.error,
            isLoading: state.isLoading,
            hasNextPage: state.hasNextPage,
          );
    final List<Post> ordered = sorted.pages?.firstOrNull ?? loaded;
    Widget itemBuilder(context, Post post, int index) {
      final StudioRepository repository = StudioRepository(
        database: context.read<AppStorage>().sqlite,
      );
      final Client? client = context.read<Client?>();
      return ImageCacheSizeProvider(
        size: TileLayout.of(context).tileSize * 2,
        child: _PublishedSourceTile(
          host: host,
          post: post,
          mark: marks[post.id],
          renamedTitle: titles[post.id],
          showKindLabel: showKindLabel,
          onMark: onMark,
          onToggleNsfw: onToggleNsfw,
          onMedium: onMedium,
          onRename: onRename,
          // §467: swipe through this source section's posts.
          siblings: [
            for (final Post sibling in ordered)
              CreatorDetailSibling.source(
                host: host,
                post: sibling,
                repository: repository,
                kind: marks[sibling.id]?.kind,
                mark: marks[sibling.id],
                renamedTitle: titles[sibling.id],
                clientOverride: client,
              ),
          ],
          siblingIndex: index,
        ),
      );
    }

    return SliverSkeletonPaging<Post>(
      state: sorted,
      fetchNextPage: fetchNextPage,
      ghost: PostGhost.new,
      builder: (context, state, fetchNextPage) => PagedSliverGrid<int, Post>(
        showNewPageErrorIndicatorAsGridChild: false,
        showNewPageProgressIndicatorAsGridChild: false,
        showNoMoreItemsIndicatorAsGridChild: false,
        state: state,
        fetchNextPage: fetchNextPage,
        builderDelegate: defaultPagedChildBuilderDelegate<Post>(
          onRetry: fetchNextPage,
          onEmpty: Text(context.tr('No posts')),
          onError: Text(
            '${context.tr('Failed to load posts')}${state.error == null ? '' : '\n${publishedErrorText(state.error!)}'}',
          ),
          onEnd: Text(context.tr('No more posts')),
          itemBuilder: itemBuilder,
        ),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: TileLayout.of(context).crossAxisCount,
          childAspectRatio: 1 / TileLayout.of(context).tileHeightFactor,
        ),
      ),
    );
  }
}

/// One source upload in a Creator section (§148): the post
/// tile, its category badge at the top right and the ⋮
/// organize menu below at the bottom right, like a Comics
/// page card and the manual tile (§147) — Creator details /
/// category, Move to… a folder of its own section, and Move
/// up / Move down / Remove from folder while filed. The post
/// enters the folder as itself (`post:host:id`, §140), never
/// re-imported as a manual duplicate. An unmarked upload
/// (Creator All) has no section yet, so Move to… opens the
/// category menu first; picking a category there opens that
/// category's folder menu (§140).
class _PublishedSourceTile extends StatefulWidget {
  const _PublishedSourceTile({
    required this.host,
    required this.post,
    required this.mark,
    required this.renamedTitle,
    required this.showKindLabel,
    required this.onMark,
    required this.onToggleNsfw,
    required this.onMedium,
    required this.onRename,
    this.siblings,
    this.siblingIndex = 0,
  });

  final String host;
  final Post post;
  final PublishedWorkMark? mark;

  /// Local rename override (§148), shown instead of the
  /// imported name when set.
  final String? renamedTitle;
  final bool showKindLabel;
  final void Function(Post post, PublishedWorkKind? kind) onMark;
  final void Function(Post post) onToggleNsfw;
  final void Function(Post post, StudioMedium? medium) onMedium;
  final void Function(Post post, String? title) onRename;

  /// §467: section siblings for swipe to the next element.
  final List<CreatorDetailSibling>? siblings;
  final int siblingIndex;

  @override
  State<_PublishedSourceTile> createState() => _PublishedSourceTileState();
}

class _PublishedSourceTileState extends State<_PublishedSourceTile> {
  final GlobalKey<PopupMenuButtonState<_MarkMenuAction>> _badgeKey =
      GlobalKey<PopupMenuButtonState<_MarkMenuAction>>();

  /// The folder of its section this post is filed in, if any.
  String? _folderId;

  String get _itemId => publishedPostFolderItemId(widget.host, widget.post.id);

  @override
  void initState() {
    super.initState();
    SectionFoldersStore.version.addListener(_refreshFolder);
    _refreshFolder();
  }

  @override
  void didUpdateWidget(_PublishedSourceTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.host != widget.host ||
        oldWidget.post.id != widget.post.id ||
        oldWidget.mark?.kind != widget.mark?.kind) {
      _folderId = null;
      _refreshFolder();
    }
  }

  @override
  void dispose() {
    SectionFoldersStore.version.removeListener(_refreshFolder);
    super.dispose();
  }

  Future<void> _refreshFolder() async {
    final PublishedWorkKind? kind = widget.mark?.kind;
    if (kind == null) {
      if (_folderId != null && mounted) setState(() => _folderId = null);
      return;
    }
    final String itemId = _itemId;
    final String section = publishedFolderSection(kind);
    final List<SectionFolder> folders = await SectionFoldersStore.all();
    if (!mounted || itemId != _itemId || widget.mark?.kind != kind) return;
    final String? folderId = folders
        .where(
          (folder) =>
              folder.section == section && folder.itemIds.contains(itemId),
        )
        .firstOrNull
        ?.id;
    if (folderId != _folderId) setState(() => _folderId = folderId);
  }

  @override
  Widget build(BuildContext context) {
    final Post post = widget.post;
    final PublishedWorkMark? mark = widget.mark;
    if (isSkeleton(context)) return PostTile(post: post);
    // The ⋮ sits below, above the optional post-info bar so
    // it never covers the rating segment.
    return ValueListenableBuilder<bool>(
      valueListenable: context.read<Settings>().showPostInfo,
      builder: (context, showPostInfo, _) {
        final double bottom = showPostInfo ? 28 : 0;
        return Stack(
          fit: StackFit.expand,
          children: [
            PostTile(
              post: post,
              // §409: Creator detail (Gallery shape), keeping
              // this section's own source client.
              onTap: () => openCreatorSourceDetail(
                context,
                host: widget.host,
                post: post,
                kind: mark?.kind,
                mark: mark,
                renamedTitle: widget.renamedTitle,
                clientOverride: context.read<Client?>(),
                siblings: widget.siblings,
                initialIndex: widget.siblingIndex,
              ),
            ),
            Positioned(
              top: 4,
              right: 4,
              child: _MarkBadge(
                menuKey: _badgeKey,
                mark: mark?.kind,
                medium: mark?.medium,
                nsfw: effectivePublishedNsfw(mark: mark, rating: post.rating),
                onSelected: (kind) => widget.onMark(post, kind),
                // An unmarked post has no stored flag to flip —
                // its NSFW state comes from its rating — so the
                // menu's NSFW row is disabled until it is
                // categorized.
                onToggleNsfw: mark == null
                    ? null
                    : () => widget.onToggleNsfw(post),
                // Same for the medium: an unmarked post has no
                // stored medium to set.
                onMediumSelected: mark == null
                    ? null
                    : (medium) => widget.onMedium(post, medium),
                onMoveToFolder: mark == null
                    ? null
                    : () => moveSectionItemToFolder(
                        context,
                        section: publishedFolderSection(mark.kind),
                        label: mark.kind.label,
                        itemId: _itemId,
                      ),
                onRemoveFromFolder: mark == null
                    ? null
                    : () => removeSectionItemFromFolder(
                        section: publishedFolderSection(mark.kind),
                        itemId: _itemId,
                      ),
              ),
            ),
            // §148: name, source and date below, like a
            // manual work's caption.
            Positioned(
              left: 0,
              right: 0,
              bottom: bottom,
              child: IgnorePointer(
                child: Container(
                  color: Colors.black54,
                  padding: const EdgeInsets.fromLTRB(8, 4, 40, 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.renamedTitle ??
                            publishedPostTitle(post, widget.host),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white),
                      ),
                      Text(
                        [
                          widget.host,
                          if (publishedDateLabel(post.createdAt).isNotEmpty)
                            publishedDateLabel(post.createdAt),
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (widget.showKindLabel)
              Positioned(
                left: 4,
                bottom: bottom + 52,
                child: Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(
                    mark?.kind.label ?? 'Unmarked',
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              ),
            // §148: the ⋮ below, like Comics/manual — source
            // uploads organize into their section's folders
            // without opening the post or the badge menu.
            Positioned(
              right: 0,
              bottom: bottom,
              child: Material(
                color: Colors.black54,
                child: PopupMenuButton<String>(
                  tooltip: context.tr('Organize item'),
                  icon: const Icon(Icons.more_vert, color: Colors.white),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  onSelected: (value) async {
                    switch (value) {
                      case 'details':
                        _badgeKey.currentState?.showButtonMenu();
                      case 'rename':
                        if (!context.mounted) return;
                        final ({bool saved, String? title})? renamed =
                            await showPublishedRenameDialog(
                              context,
                              current:
                                  widget.renamedTitle ??
                                  publishedPostTitle(post, widget.host),
                              allowReset: widget.renamedTitle != null,
                            );
                        if (renamed != null && renamed.saved) {
                          widget.onRename(post, renamed.title);
                        }
                      case 'up':
                        await SectionFoldersStore.moveItemInFolder(
                          folderId: _folderId!,
                          itemId: _itemId,
                          delta: -1,
                        );
                      case 'down':
                        await SectionFoldersStore.moveItemInFolder(
                          folderId: _folderId!,
                          itemId: _itemId,
                          delta: 1,
                        );
                      case 'move':
                        if (mark == null) {
                          // No section yet: categorize first,
                          // which opens that category's folder
                          // menu in Creator All (§140).
                          _badgeKey.currentState?.showButtonMenu();
                        } else if (context.mounted) {
                          await moveSectionItemToFolder(
                            context,
                            section: publishedFolderSection(mark.kind),
                            label: mark.kind.label,
                            itemId: _itemId,
                          );
                        }
                      case 'remove':
                        if (mark != null) {
                          await removeSectionItemFromFolder(
                            section: publishedFolderSection(mark.kind),
                            itemId: _itemId,
                          );
                        }
                      case 'share':
                      case 'export':
                        // §495: the post's own complete document
                        // (post_share, §491), with the Creator
                        // rename/category/medium/NSFW riding in
                        // the shared copy — the source post and
                        // its detail are untouched, and the
                        // detail menu is not duplicated here.
                        if (!context.mounted) return;
                        final String creatorLine = [
                          if (mark != null)
                            'Creator category: ${mark.kind.label}',
                          if (mark?.medium != null)
                            'Medium: ${mark!.medium!.label}',
                          if (effectivePublishedNsfw(
                            mark: mark,
                            rating: post.rating,
                          ))
                            'NSFW',
                        ].join(' · ');
                        // §531: notes added to this Creator
                        // post export complete from the tile
                        // too, not only from its detail.
                        final String? notesSection =
                            await creatorNotesExportSection(
                              context,
                              repository: StudioRepository(
                                database: context.read<AppStorage>().sqlite,
                              ),
                              itemKey: creatorSourceItemKey(
                                widget.host,
                                post.id,
                              ),
                            );
                        if (!context.mounted) return;
                        await shareOrExportPost(
                          context,
                          post.copyWith(
                            description: [
                              if (widget.renamedTitle?.trim().isNotEmpty ??
                                  false)
                                widget.renamedTitle!.trim(),
                              if (post.description.trim().isNotEmpty)
                                post.description.trim(),
                              if (creatorLine.isNotEmpty) creatorLine,
                            ].join('\n\n'),
                          ),
                          export: value == 'export',
                          shareUrl: post.sources.firstOrNull,
                          artistName: creatorArtistName(post),
                          host: widget.host,
                          fallbackTitle:
                              widget.renamedTitle ??
                              publishedPostTitle(post, widget.host),
                          notesSection: notesSection,
                        );
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'details',
                      child: Text(context.tr('Creator details / category')),
                    ),
                    PopupMenuItem(
                      value: 'rename',
                      child: Text(context.tr('Rename')),
                    ),
                    // §495: Share/Export beside Rename.
                    Share.popupMenuItem(context: context),
                    Share.exportPopupMenuItem(context: context),
                    if (_folderId != null) ...[
                      PopupMenuItem(
                        value: 'up',
                        child: Text(context.tr('Move up')),
                      ),
                      PopupMenuItem(
                        value: 'down',
                        child: Text(context.tr('Move down')),
                      ),
                    ],
                    PopupMenuItem(
                      value: 'move',
                      child: Text(context.tr('Move to…')),
                    ),
                    if (_folderId != null)
                      PopupMenuItem(
                        value: 'remove',
                        child: Text(context.tr('Remove from folder')),
                      ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Rename dialog for a Creator work (§148): edits the name
/// shown in the app only — a source post is never touched.
/// With [allowReset], Reset name clears the local override
/// back to the imported name. Returns null on cancel.
Future<({bool saved, String? title})?> showPublishedRenameDialog(
  BuildContext context, {
  required String current,
  bool allowReset = false,
}) {
  final TextEditingController controller = TextEditingController(text: current);
  return showDialog<({bool saved, String? title})>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(context.tr('Rename')),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Name'),
        onSubmitted: (value) =>
            Navigator.of(context).pop((saved: true, title: value)),
      ),
      actions: [
        if (allowReset)
          TextButton(
            onPressed: () =>
                Navigator.of(context).pop((saved: true, title: null)),
            child: Text(context.tr('Reset name')),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(context).pop((saved: true, title: controller.text)),
          child: Text(context.tr('Save')),
        ),
      ],
    ),
  );
}

/// One choice in the [_MarkBadge] menu: pick a category, flip
/// the NSFW flag without re-categorizing, or set the medium
/// without re-categorizing (null medium with `setMedium` clears
/// it back to unset).
typedef _MarkMenuAction = ({
  PublishedWorkKind? kind,
  bool toggleNsfw,
  StudioMedium? medium,
  bool setMedium,
  bool createCategory,
  bool moveToFolder,
  bool removeFromFolder,
});

/// The badge on a published post's tile: an outlined bookmark when
/// unmarked, a handshake for a commission, a palette for an
/// artwork, a swap for an art trade, a heart for a fan art, a
/// sparkle for a YCH. Tap it for a menu listing all six options
/// and pick one directly — Uncategorized clears the mark — plus a
/// checkable NSFW row at the
/// bottom that flips the stored flag without changing the
/// category, and a Medio section (Digital / Tradicional / Mixed
/// Media / Sin definir) that sets the stored medium the same way.
/// The NSFW row shows the effective state (stored flag when
/// marked, rating-derived otherwise) and is disabled when there
/// is no stored flag to flip ([onToggleNsfw] is null, i.e. the
/// post is unmarked — categorize it first); the Medio rows are
/// disabled for the same reason ([onMediumSelected] is null).
class _MarkBadge extends StatelessWidget {
  const _MarkBadge({
    required this.mark,
    required this.onSelected,
    this.menuKey,
    this.medium,
    this.nsfw = false,
    this.onToggleNsfw,
    this.onMediumSelected,
    this.onMoveToFolder,
    this.onRemoveFromFolder,
    this.allowUncategorized = true,
  });

  /// Lets the tile's ⋮ menu (§148) open this badge menu for
  /// its Creator details / category entry.
  final GlobalKey<PopupMenuButtonState<_MarkMenuAction>>? menuKey;

  final PublishedWorkKind? mark;

  final void Function(PublishedWorkKind? kind) onSelected;

  /// Stored medium, shown checked on its Medio row.
  final StudioMedium? medium;

  /// Effective NSFW state, shown checked on the NSFW row.
  final bool nsfw;

  /// Flips the stored NSFW flag; null disables the NSFW row.
  final VoidCallback? onToggleNsfw;

  /// Sets the stored medium (null clears it back to unset); null
  /// disables the Medio rows.
  final void Function(StudioMedium? medium)? onMediumSelected;

  /// Folder organization (§140); null while uncategorized.
  final VoidCallback? onMoveToFolder;
  final VoidCallback? onRemoveFromFolder;

  /// Manual entries always have a kind, so their menu hides
  /// Uncategorized.
  final bool allowUncategorized;

  @override
  Widget build(BuildContext context) {
    final String current = mark?.label ?? 'Uncategorized';
    return Material(
      color: Theme.of(context).colorScheme.surface.withAlpha(200),
      shape: const CircleBorder(),
      child: PopupMenuButton<_MarkMenuAction>(
        key: menuKey,
        tooltip: 'Categorize ($current)',
        onSelected: (action) async {
          if (action.moveToFolder) {
            onMoveToFolder?.call();
          } else if (action.removeFromFolder) {
            onRemoveFromFolder?.call();
          } else if (action.createCategory) {
            final CustomCategoryDefinition? created =
                await createCustomCategory(
                  context,
                  creator: true,
                  existingLabels: [
                    ...PublishedWorkKind.values.map((kind) => kind.label),
                    ...storedCustomCategories(
                      context,
                      creator: true,
                    ).map((category) => category.label),
                    if (mark?.isCustom == true) mark!.label,
                  ],
                );
            if (created != null) {
              onSelected(PublishedWorkKind.custom(created));
            }
          } else if (action.setMedium) {
            onMediumSelected?.call(action.medium);
          } else if (action.toggleNsfw) {
            onToggleNsfw?.call();
          } else {
            onSelected(action.kind);
          }
        },
        itemBuilder: (context) => [
          if (allowUncategorized)
            PopupMenuItem<_MarkMenuAction>(
              value: (
                kind: null,
                toggleNsfw: false,
                medium: null,
                setMedium: false,
                createCategory: false,
                moveToFolder: false,
                removeFromFolder: false,
              ),
              child: _MarkMenuRow(
                icon: publishedWorkKindIcon(null),
                label: context.tr('Uncategorized'),
                selected: mark == null,
              ),
            ),
          for (final PublishedWorkKind kind in <PublishedWorkKind>[
            ...PublishedWorkKind.values,
            for (final CustomCategoryDefinition definition
                in storedCustomCategories(context, creator: true))
              PublishedWorkKind.custom(definition),
            if (mark?.isCustom == true &&
                !storedCustomCategories(
                  context,
                  creator: true,
                ).any((definition) => definition.encodedName == mark!.name))
              mark!,
          ])
            PopupMenuItem<_MarkMenuAction>(
              value: (
                kind: kind,
                toggleNsfw: false,
                medium: null,
                setMedium: false,
                createCategory: false,
                moveToFolder: false,
                removeFromFolder: false,
              ),
              child: _MarkMenuRow(
                icon: publishedWorkKindIcon(kind),
                iconWidget: kind.custom == null
                    ? null
                    : CustomCategoryIcon(category: kind.custom!, size: 20),
                label: kind.label,
                selected: mark == kind,
              ),
            ),
          PopupMenuItem<_MarkMenuAction>(
            value: (
              kind: null,
              toggleNsfw: false,
              medium: null,
              setMedium: false,
              createCategory: true,
              moveToFolder: false,
              removeFromFolder: false,
            ),
            child: _MarkMenuRow(
              icon: Icons.add,
              label: context.tr('Create new category…'),
              selected: false,
            ),
          ),
          PopupMenuItem<_MarkMenuAction>(
            value: (
              kind: null,
              toggleNsfw: false,
              medium: null,
              setMedium: false,
              createCategory: false,
              moveToFolder: true,
              removeFromFolder: false,
            ),
            enabled: onMoveToFolder != null,
            child: _MarkMenuRow(
              icon: Icons.folder_outlined,
              label: context.tr('Move to…'),
              selected: false,
            ),
          ),
          PopupMenuItem<_MarkMenuAction>(
            value: (
              kind: null,
              toggleNsfw: false,
              medium: null,
              setMedium: false,
              createCategory: false,
              moveToFolder: false,
              removeFromFolder: true,
            ),
            enabled: onRemoveFromFolder != null,
            child: _MarkMenuRow(
              icon: Icons.folder_off_outlined,
              label: context.tr('Remove from folder'),
              selected: false,
            ),
          ),
          const PopupMenuDivider(),
          PopupMenuItem<_MarkMenuAction>(
            value: (
              kind: null,
              toggleNsfw: true,
              medium: null,
              setMedium: false,
              createCategory: false,
              moveToFolder: false,
              removeFromFolder: false,
            ),
            enabled: onToggleNsfw != null,
            child: _MarkMenuRow(
              icon: Icons.visibility_off,
              label: 'NSFW',
              selected: nsfw,
            ),
          ),
          const PopupMenuDivider(),
          const PopupMenuItem<_MarkMenuAction>(
            enabled: false,
            child: Text('Medio', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          PopupMenuItem<_MarkMenuAction>(
            value: (
              kind: null,
              toggleNsfw: false,
              medium: null,
              setMedium: true,
              createCategory: false,
              moveToFolder: false,
              removeFromFolder: false,
            ),
            enabled: onMediumSelected != null,
            child: _MarkMenuRow(
              icon: Icons.help_outline,
              label: 'Sin definir',
              selected: medium == null,
            ),
          ),
          for (final StudioMedium mediumOption in StudioMedium.values)
            PopupMenuItem<_MarkMenuAction>(
              value: (
                kind: null,
                toggleNsfw: false,
                medium: mediumOption,
                setMedium: true,
                createCategory: false,
                moveToFolder: false,
                removeFromFolder: false,
              ),
              enabled: onMediumSelected != null,
              child: _MarkMenuRow(
                icon: Icons.brush,
                label: mediumOption.label,
                selected: medium == mediumOption,
              ),
            ),
        ],
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: mark?.custom != null
              ? CustomCategoryIcon(category: mark!.custom!, size: 20)
              : Icon(
                  publishedWorkKindIcon(mark),
                  size: 20,
                  color: mark == null
                      ? Theme.of(context).colorScheme.onSurfaceVariant
                      : Theme.of(context).colorScheme.primary,
                ),
        ),
      ),
    );
  }
}

class _MarkMenuRow extends StatelessWidget {
  const _MarkMenuRow({
    required this.icon,
    this.iconWidget,
    required this.label,
    required this.selected,
  });

  final IconData icon;
  final Widget? iconWidget;

  final String label;

  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        iconWidget ?? Icon(icon, size: 20),
        const SizedBox(width: 12),
        Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
        if (selected) ...[
          const SizedBox(width: 12),
          const Icon(Icons.check, size: 20),
        ],
      ],
    );
  }
}

/// The "Manual" section: hand-added works in the same tile grid,
/// with the kind badge menu and a delete button on each tile.
/// It renders first on the page, above the source sections
/// (Okami's rule, 2026-12-05: manually added works are the
/// priority and must appear at the top).
/// Creator Comics inside All (Okami 2026-12-12): the same
/// comics, opening the same reader; hidden when none.
class _AllComicsSection extends StatelessWidget {
  const _AllComicsSection();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: CreatorComicsStore.version,
      builder: (context, _, _) => FutureBuilder<List<CreatorComic>>(
        future: CreatorComicsStore.all(scope: 'creator'),
        builder: (context, snapshot) {
          final List<CreatorComic> comics = (snapshot.data ?? const [])
              .where((c) => !(nsfwHiddenSwitch.value && c.nsfw))
              .toList();
          if (comics.isEmpty) {
            return const SliverToBoxAdapter(child: SizedBox.shrink());
          }
          return SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
                  child: Text(
                    'Comics (${comics.length})',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ),
              SliverPadding(
                padding: defaultActionListPadding,
                sliver: SliverGrid(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final CreatorComic comic = comics[index];
                    return Card(
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                CreatorComicReaderPage(comic: comic),
                          ),
                        ),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (comic.cover != null)
                              CoverImage(
                                image: comic.cover!,
                                interactive: false,
                              )
                            else
                              const Center(
                                child: Icon(Icons.auto_stories, size: 40),
                              ),
                            Positioned(
                              left: 4,
                              bottom: 4,
                              child: Chip(
                                visualDensity: VisualDensity.compact,
                                label: Text(
                                  comic.title,
                                  style: const TextStyle(fontSize: 11),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }, childCount: comics.length),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: TileLayout.of(context).crossAxisCount,
                    childAspectRatio:
                        1 / TileLayout.of(context).tileHeightFactor,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ManualSection extends StatelessWidget {
  const _ManualSection({
    required this.entries,
    required this.repository,
    this.askFolderOnCategorize = false,
  });

  final List<ManualPublishedWork> entries;

  final StudioRepository repository;

  /// Creator All (§140): choosing a category also opens that
  /// category's folder menu.
  final bool askFolderOnCategorize;

  @override
  Widget build(BuildContext context) {
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
            child: Text(
              'Manual (${entries.length})',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        ),
        SliverPadding(
          padding: defaultActionListPadding,
          sliver: SliverGrid(
            delegate: SliverChildBuilderDelegate(
              (context, index) => ManualPublishedTile(
                entry: entries[index],
                repository: repository,
                askFolderOnCategorize: askFolderOnCategorize,
                siblings: [
                  for (final ManualPublishedWork entry in entries)
                    CreatorDetailSibling.manual(
                      entry: entry,
                      repository: repository,
                    ),
                ],
                siblingIndex: index,
              ),
              childCount: entries.length,
            ),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: TileLayout.of(context).crossAxisCount,
              childAspectRatio: 1 / TileLayout.of(context).tileHeightFactor,
            ),
          ),
        ),
      ],
    );
  }
}

/// §407: a stored thumbnail that is itself the music/video
/// file can never paint as an image — Creator Music/Video
/// tiles showed the broken-image placeholder for those.
bool manualThumbnailIsMediaFile(String? url) {
  if (url == null || url.isEmpty) return false;
  return isDirectVideoUrl(url) || isDirectAudioUrl(url);
}

/// §407: the image thumbnail of a resolved post: preview
/// first, then sample, skipping music/video file URLs.
String? manualPostThumbnailUrl(Post post) {
  for (final String? candidate in [post.preview, post.sample]) {
    if (candidate != null &&
        candidate.isNotEmpty &&
        !manualThumbnailIsMediaFile(candidate)) {
      return candidate;
    }
  }
  return null;
}

/// One manually added work: its thumbnail (or the local file, or
/// a placeholder), title and host at the bottom, the kind badge
/// menu at the top right and delete + edit buttons at the top
/// left. Tap a post URL entry to open it in the gallery post
/// detail when the link resolves ([pushResolvedPostDetail]); when
/// the link does not resolve — or is not a post link at all — it
/// falls back to the browser. Tap a local file, a direct image
/// URL, or an entry whose manual metadata (tags, description,
/// publication links, requester) should win to open the
/// manual-data viewer ([ManualWorkViewerPage]) instead. While a
/// link resolves, the tile shows a spinner. The edit button opens
/// the metadata editor for the entry — any manually uploaded file
/// stays editable, not just at add time.
///
/// Public (not `_ManualTile`) because the creator Home reuses
/// this exact tile — same look, same tap behavior — for its
/// "Recent <kind>" grids.
class ManualPublishedTile extends StatefulWidget {
  const ManualPublishedTile({
    super.key,
    required this.entry,
    required this.repository,
    this.linkResolver,
    this.askFolderOnCategorize = false,
    this.siblings,
    this.siblingIndex = 0,
  });

  final ManualPublishedWork entry;

  final StudioRepository repository;

  /// Creator All (§140): choosing a category also opens that
  /// category's folder menu; Root/cancel sends it to the
  /// section normally.
  final bool askFolderOnCategorize;

  /// The cached link resolver, injected by tests; the shared
  /// [resolvePublicationLink] is used when none is given.
  final PublicationLinkResolver? linkResolver;

  /// §467: section siblings for swipe to the next element.
  final List<CreatorDetailSibling>? siblings;
  final int siblingIndex;

  @override
  State<ManualPublishedTile> createState() => _ManualPublishedTileState();
}

class _ManualPublishedTileState extends State<ManualPublishedTile> {
  /// §407 cached cover/frame and resolved-thumbnail loads,
  /// keyed so scrolling/rebuilds never re-extract/re-fetch.
  String? _coverKey;
  Future<String?>? _coverFuture;
  String? _thumbKey;
  Future<String?>? _thumbFuture;

  Future<String?> _localCover(ManualPublishedWork entry) {
    final String key = entry.localFile ?? '';
    if (_coverKey != key) {
      _coverKey = key;
      _coverFuture = () async {
        final File? file = await widget.repository.localManualFile(key);
        if (file == null) return null;
        // Embedded cover, else a real frame for video
        // (Android retriever), shared with Multimedia.
        return saveEmbeddedMediaCover(
          file.path,
          video: entry.contentType == 'video',
        );
      }();
    }
    return _coverFuture!;
  }

  Future<String?> _resolvedThumbnail(ManualPublishedWork entry) {
    final String key = entry.url;
    if (_thumbKey != key) {
      _thumbKey = key;
      _thumbFuture = () async {
        try {
          final String? cookie = isFurAffinityHost(entry.host)
              ? await _faCookie()
              : null;
          final PublicationLinkResolution result =
              await (widget.linkResolver?.resolve(
                    entry.url,
                    furAffinityCookie: cookie,
                  ) ??
                  resolvePublicationLink(entry.url, furAffinityCookie: cookie));
          return result is PublicationLinkResolved
              ? manualPostThumbnailUrl(result.post)
              : null;
        } on Object {
          return null;
        }
      }();
    }
    return _thumbFuture!;
  }

  /// §147: the folder of its own section this work is filed
  /// in, if any — the ⋮ menu below (Comics pattern) offers
  /// Move up / Move down / Remove only inside a folder.
  String? _folderId;

  @override
  void initState() {
    super.initState();
    SectionFoldersStore.version.addListener(_refreshFolder);
    _refreshFolder();
  }

  @override
  void dispose() {
    SectionFoldersStore.version.removeListener(_refreshFolder);
    super.dispose();
  }

  Future<void> _refreshFolder() async {
    final ManualPublishedWork entry = widget.entry;
    if (entry.id == null) return;
    final List<SectionFolder> folders = await SectionFoldersStore.all();
    if (!mounted) return;
    final String? folderId = folders
        .where(
          (folder) =>
              folder.section == publishedFolderSection(entry.kind) &&
              folder.itemIds.contains('${entry.id}'),
        )
        .firstOrNull
        ?.id;
    if (folderId != _folderId) setState(() => _folderId = folderId);
  }

  /// The stored FurAffinity session cookies, for the resolutions
  /// that need them (see [furAffinitySessionCookie]); null when
  /// there is no FA session or the load fails.
  Future<String?> _faCookie() async {
    try {
      return await furAffinitySessionCookie(context);
    } on Object {
      return null;
    }
  }

  Future<void> _open() async {
    // §409: every Creator element opens the Gallery-shaped
    // Creator detail (Edit/Notes/references/folder Pool),
    // manual file or published link alike.
    await openCreatorManualDetail(
      context,
      entry: widget.entry,
      repository: widget.repository,
      linkResolver: widget.linkResolver,
      siblings: widget.siblings,
      initialIndex: widget.siblingIndex,
    );
  }

  Future<void> _edit() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (context) => ManualWorkEditorPage(
          repository: widget.repository,
          existing: widget.entry,
          linkResolver: widget.linkResolver,
          comicLinkOptions: creatorComicLinkCallbacks(
            widget.repository,
          ).options,
          onComicLinkSaved: creatorComicLinkCallbacks(widget.repository).apply,
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final ManualPublishedWork entry = widget.entry;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Delete this entry?')),
        content: Text(
          entry.isLocalFile
              ? '"${entry.title}" and its local file will be deleted.'
              : '"${entry.title}" will be removed from this page.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.tr('Delete')),
          ),
        ],
      ),
    );
    if (confirmed == true && entry.id != null) {
      await widget.repository.deleteManualPublished(entry.id!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ManualPublishedWork entry = widget.entry;
    final Widget image;
    if (entry.cover != null) {
      // Hover cover (§143) wins over the thumbnail.
      image = CoverImage(image: entry.cover!, interactive: false);
    } else if (entry.localFile != null && entry.contentType == 'image') {
      image = FutureBuilder<File?>(
        future: widget.repository.localManualFile(entry.localFile!),
        builder: (context, snapshot) {
          final File? file = snapshot.data;
          if (file == null) {
            return const _ManualTilePlaceholder(icon: Icons.broken_image);
          }
          return Image.file(
            file,
            fit: BoxFit.cover,
            errorBuilder: (context, _, _) =>
                const _ManualTilePlaceholder(icon: Icons.broken_image),
          );
        },
      );
    } else if (entry.localFile != null &&
        (entry.contentType == 'video' || entry.contentType == 'music')) {
      // §407: local video/music shows its embedded cover or
      // a real frame, not the placeholder icon.
      image = FutureBuilder<String?>(
        future: _localCover(entry),
        builder: (context, snapshot) {
          final String? cover = snapshot.data;
          if (cover == null || cover.isEmpty) {
            return _ManualTilePlaceholder(
              icon: entry.contentType == 'video'
                  ? Icons.video_library
                  : Icons.music_note,
            );
          }
          return Image.file(
            File(cover),
            fit: BoxFit.cover,
            errorBuilder: (context, _, _) => _ManualTilePlaceholder(
              icon: entry.contentType == 'video'
                  ? Icons.video_library
                  : Icons.music_note,
            ),
          );
        },
      );
    } else if (youtubeThumbnailUrl(entry.url) != null) {
      image = Image.network(
        youtubeThumbnailUrl(entry.url)!,
        fit: BoxFit.cover,
        errorBuilder: (context, _, _) =>
            const _ManualTilePlaceholder(icon: Icons.video_library),
      );
    } else if (entry.thumbnailUrl != null &&
        !manualThumbnailIsMediaFile(entry.thumbnailUrl)) {
      image = Image.network(
        entry.thumbnailUrl!,
        headers: mediaHttpHeaders(entry.thumbnailUrl!),
        fit: BoxFit.cover,
        errorBuilder: (context, _, _) =>
            const _ManualTilePlaceholder(icon: Icons.broken_image),
      );
    } else if (entry.url.isNotEmpty &&
        (entry.contentType == 'video' || entry.contentType == 'music')) {
      // §407: no usable stored thumbnail (missing, or the
      // video/music file itself): resolve the post link
      // like Creator open does and show its real cover.
      image = FutureBuilder<String?>(
        future: _resolvedThumbnail(entry),
        builder: (context, snapshot) {
          final String? thumb = snapshot.data;
          if (thumb == null || thumb.isEmpty) {
            return _ManualTilePlaceholder(
              icon: entry.contentType == 'video'
                  ? Icons.video_library
                  : Icons.music_note,
            );
          }
          return Image.network(
            thumb,
            headers: mediaHttpHeaders(thumb),
            fit: BoxFit.cover,
            errorBuilder: (context, _, _) => _ManualTilePlaceholder(
              icon: entry.contentType == 'video'
                  ? Icons.video_library
                  : Icons.music_note,
            ),
          );
        },
      );
    } else {
      image = _ManualTilePlaceholder(
        icon: switch (entry.contentType) {
          'music' => Icons.music_note,
          'video' => Icons.video_library,
          'writing' => Icons.menu_book,
          _ => Icons.image,
        },
      );
    }
    final String dateLabel = publishedDateLabel(
      entry.uploadDate ?? entry.createdAt,
    );
    final String subtitle = [
      entry.isLocalFile ? 'Local file' : entry.host,
      if (dateLabel.isNotEmpty) dateLabel,
    ].join(' · ');
    return Stack(
      fit: StackFit.expand,
      children: [
        InkWell(onTap: _open, child: image),
        // §414: play in the corner, never centered.
        if (entry.contentType == 'music' || entry.contentType == 'video')
          const ElementPlayCorner(),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          // The caption is only text: let taps fall through to
          // the tile's InkWell below, or tapping the title
          // would do nothing.
          child: IgnorePointer(
            child: Container(
              color: Colors.black54,
              // §147: room for the ⋮ organize menu at the
              // bottom right, like a Comics page card.
              padding: const EdgeInsets.fromLTRB(8, 4, 40, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    entry.title.isEmpty ? 'Untitled' : entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
        ),
        // §147: the ⋮ below, like Comics — Move to folder /
        // Remove from folder without opening Edit work (the
        // badge menu above keeps the same actions).
        if (entry.id != null)
          Positioned(
            right: 0,
            bottom: 0,
            // §154: explicit white ⋮ on a dark ground, like the
            // source tile — the default icon color vanished
            // against the caption on Okami's phone (Artworks
            // Manual OwO, 2026-12-12: "No tienen los 3
            // puntitos").
            child: Material(
              color: Colors.black54,
              child: PopupMenuButton<String>(
                tooltip: context.tr('Organize item'),
                icon: const Icon(Icons.more_vert, color: Colors.white),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                onSelected: (value) async {
                  switch (value) {
                    case 'details':
                      await _edit();
                    case 'rename':
                      if (!context.mounted) return;
                      final ({bool saved, String? title})? renamed =
                          await showPublishedRenameDialog(
                            context,
                            current: entry.title,
                          );
                      if (renamed != null &&
                          renamed.saved &&
                          (renamed.title?.trim().isNotEmpty ?? false)) {
                        await widget.repository.updateManualPublished(
                          entry.copyWith(title: renamed.title!.trim()),
                        );
                      }
                    case 'up':
                      await SectionFoldersStore.moveItemInFolder(
                        folderId: _folderId!,
                        itemId: '${entry.id}',
                        delta: -1,
                      );
                    case 'down':
                      await SectionFoldersStore.moveItemInFolder(
                        folderId: _folderId!,
                        itemId: '${entry.id}',
                        delta: 1,
                      );
                    case 'move':
                      if (!context.mounted) return;
                      await moveSectionItemToFolder(
                        context,
                        section: publishedFolderSection(entry.kind),
                        label: entry.kind.label,
                        itemId: '${entry.id}',
                      );
                    case 'remove':
                      await removeSectionItemFromFolder(
                        section: publishedFolderSection(entry.kind),
                        itemId: '${entry.id}',
                      );
                    case 'share':
                    case 'export':
                      // §495: the complete manual element (local
                      // file as-is, kind/medium/requester,
                      // depicted characters, published links) —
                      // more than its Creator-detail post
                      // document carries.
                      if (!context.mounted) return;
                      await shareOrExportManualWork(
                        context,
                        entry,
                        repository: widget.repository,
                        export: value == 'export',
                      );
                  }
                },
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: 'details',
                    child: Text(context.tr('Creator details / category')),
                  ),
                  PopupMenuItem(
                    value: 'rename',
                    child: Text(context.tr('Rename')),
                  ),
                  // §495: Share/Export beside Rename.
                  Share.popupMenuItem(context: context),
                  Share.exportPopupMenuItem(context: context),
                  if (_folderId != null) ...[
                    PopupMenuItem(
                      value: 'up',
                      child: Text(context.tr('Move up')),
                    ),
                    PopupMenuItem(
                      value: 'down',
                      child: Text(context.tr('Move down')),
                    ),
                  ],
                  PopupMenuItem(
                    value: 'move',
                    child: Text(context.tr('Move to…')),
                  ),
                  if (_folderId != null)
                    PopupMenuItem(
                      value: 'remove',
                      child: Text(context.tr('Remove from folder')),
                    ),
                ],
              ),
            ),
          ),
        Positioned(
          top: 4,
          left: 4,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _TileCircleButton(
                icon: Icons.delete,
                tooltip: context.tr('Delete'),
                onTap: () => _confirmDelete(context),
              ),
              const SizedBox(width: 4),
              _TileCircleButton(
                icon: Icons.edit,
                tooltip: context.tr('Edit'),
                onTap: _edit,
              ),
            ],
          ),
        ),
        Positioned(
          top: 4,
          right: 4,
          child: _MarkBadge(
            mark: entry.kind,
            medium: entry.medium,
            nsfw: entry.nsfw,
            allowUncategorized: false,
            onSelected: (kind) async {
              if (kind == null) return;
              await widget.repository.updateManualPublished(
                entry.copyWith(kind: kind),
              );
              if (!widget.askFolderOnCategorize ||
                  entry.id == null ||
                  !context.mounted) {
                return;
              }
              await SectionFoldersStore.removePublishedItem(
                '${entry.id}',
                exceptSection: publishedFolderSection(kind),
              );
              if (!context.mounted) return;
              await chooseImportFolder(
                context,
                section: publishedFolderSection(kind),
                label: kind.label,
                itemId: '${entry.id}',
                moveExisting: true,
              );
            },
            onToggleNsfw: () => widget.repository.updateManualPublished(
              entry.copyWith(nsfw: !entry.nsfw),
            ),
            onMediumSelected: (medium) =>
                widget.repository.updateManualPublished(
                  entry.copyWith(medium: medium, clearMedium: medium == null),
                ),
            onMoveToFolder: entry.id == null
                ? null
                : () => moveSectionItemToFolder(
                    context,
                    section: publishedFolderSection(entry.kind),
                    label: entry.kind.label,
                    itemId: '${entry.id}',
                  ),
            onRemoveFromFolder: entry.id == null
                ? null
                : () => removeSectionItemFromFolder(
                    section: publishedFolderSection(entry.kind),
                    itemId: '${entry.id}',
                  ),
          ),
        ),
      ],
    );
  }
}

class _TileCircleButton extends StatelessWidget {
  const _TileCircleButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;

  final String tooltip;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surface.withAlpha(200),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Tooltip(
          message: tooltip,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(icon, size: 20),
          ),
        ),
      ),
    );
  }
}

class _ManualTilePlaceholder extends StatelessWidget {
  const _ManualTilePlaceholder({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Center(
        child: Icon(
          icon,
          size: 40,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// The "Add manually" dialog: pick a category, a medium
/// (optional — may be left unset), mark it NSFW if it is, then
/// either paste a post URL from a supported source, a direct
/// image URL, or pick a file from the device.
///
/// The dialog only collects the source and returns it as a
/// [ManualWorkPendingSource] — the full metadata editor opens
/// next and saves the entry from there. Nothing is inserted
/// here.
///
/// By post URL: the URL is parsed with [parsePublishedPostUrl];
/// the title and thumbnail are resolved at add time through the
/// client of the identity on that host ([resolvePost]) — a post
/// whose description is empty, or a host with no identity here,
/// stores `Post #<id> on <host>` with no thumbnail.
///
/// By direct image URL: the URL is stored as the entry's image
/// (the editor opens so its info can be added — the general
/// rule).
///
/// By file: the file is copied into the app support directory's
/// `studio_manual/` folder via [StudioRepository.storeLocalManualFile]
/// and the title suggestion is the file name without its
/// extension.
/// §408: shared by Creator and Multimedia. Creator keeps
/// category + Image/Video/Music/Writing + Medio; Multimedia
/// drops category and Medio and its buttons are
/// Audio/Video/Radio/Streaming.
class AddManualDialog extends StatefulWidget {
  const AddManualDialog({
    super.key,
    required this.initialKind,
    required this.repository,
    required this.resolvePost,
    this.multimedia = false,
    this.initialContentType,
  });

  final PublishedWorkKind initialKind;
  final bool multimedia;
  final String? initialContentType;

  final StudioRepository repository;

  final Future<({String title, String? thumbnailUrl})?> Function(
    String host,
    int postId,
  )
  resolvePost;

  @override
  State<AddManualDialog> createState() => _AddManualDialogState();
}

class _AddManualDialogState extends State<AddManualDialog> {
  late PublishedWorkKind _kind = widget.initialKind;

  bool _nsfw = false;

  /// Content type (§143): image/video/music/writing, or
  /// §408/§429 Multimedia music/video/radio/podcast/streaming.
  late String _contentType =
      widget.initialContentType ?? (widget.multimedia ? 'music' : 'image');

  /// Optional medium for the new entry (null = unset).
  StudioMedium? _medium;

  final TextEditingController _urlController = TextEditingController();

  String? _error;

  bool _busy = false;

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _addFromUrl() async {
    final String text = _urlController.text.trim();
    final ({String host, int? postId, String url})? parsed =
        parsePublishedPostUrl(text);
    final int? postId = parsed?.postId;
    if (parsed != null && postId != null) {
      setState(() {
        _busy = true;
        _error = null;
      });
      final ({String title, String? thumbnailUrl})? resolved = await widget
          .resolvePost(parsed.host, postId);
      final String title =
          resolved?.title ??
          manualPublishedFallbackTitle(host: parsed.host, postId: postId);
      if (!mounted) return;
      Navigator.of(context).pop(
        ManualWorkPendingSource.post(
          host: parsed.host,
          postId: postId,
          url: parsed.url,
          titleSuggestion: title,
          thumbnailUrl: resolved?.thumbnailUrl,
          kind: _kind,
          medium: _medium,
          nsfw: _nsfw,
          contentType: _contentType,
        ),
      );
      return;
    }
    // Video/music/writing by URL (§143): any http(s) link —
    // direct media file, embed page or writing page — opens
    // the metadata editor with its type and hover cover.
    if (_contentType != 'image' &&
        (text.startsWith('http://') || text.startsWith('https://'))) {
      if (!mounted) return;
      Navigator.of(context).pop(
        ManualWorkPendingSource.imageUrl(
          url: text,
          kind: _kind,
          medium: _medium,
          nsfw: _nsfw,
          contentType: _contentType,
        ),
      );
      return;
    }
    // A direct image URL is not a post link: it opens the
    // metadata editor with the URL as its image, so its info can
    // be added.
    if (isDirectImageUrl(text)) {
      if (!mounted) return;
      Navigator.of(context).pop(
        ManualWorkPendingSource.imageUrl(
          url: text,
          kind: _kind,
          medium: _medium,
          nsfw: _nsfw,
          contentType: _contentType,
        ),
      );
      return;
    }
    setState(
      () => _error =
          'That is not a post URL on a supported source '
          '(Derpibooru, e621, FurAffinity, Twitter, Bluesky, '
          'Pixiv), or a direct image URL.',
    );
  }

  Future<void> _pickFile() async {
    // A picker failure (no app to handle the pick, a denied
    // permission, a plugin error) shows an error instead of
    // silently leaving the dialog open — the reference editor
    // already does this, and the store below only catches its
    // own failures.
    final FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Pick a file to add',
        type: FileType.custom,
        allowedExtensions: switch (_contentType) {
          'music' || 'radio' || 'podcast' => const [
            'mp3',
            'm4a',
            'aac',
            'ogg',
            'opus',
            'wav',
            'flac',
          ],
          'video' || 'streaming' => const ['mp4', 'webm', 'mov', 'm4v', 'mkv'],
          'writing' => const ['txt', 'md', 'pdf', 'epub', 'docx', 'odt'],
          _ => studioImagePickerExtensions,
        },
        // On Android the picker can return a content URI it cannot
        // resolve to a path (PlatformFile.path == null, e.g. picking
        // from Google Photos): withData keeps the bytes so the file
        // still saves instead of being silently dropped.
        withData: true,
      );
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not pick a file: $e');
      return;
    }
    final List<PlatformFile> picked = result?.files ?? [];
    if (picked.isEmpty || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final PlatformFile file = picked.first;
      final String stored;
      if (file.path != null) {
        stored = await widget.repository.storeLocalManualFile(
          File(file.path!),
          file.name,
        );
      } else if (file.bytes != null) {
        stored = await widget.repository.storeLocalManualFileBytes(
          file.bytes!,
          file.name,
        );
      } else {
        throw Exception('the picked file has no readable data');
      }
      if (!mounted) return;
      Navigator.of(context).pop(
        ManualWorkPendingSource.localFile(
          localFile: stored,
          titleSuggestion: p.basenameWithoutExtension(file.name),
          kind: _kind,
          medium: _medium,
          nsfw: _nsfw,
          contentType: _contentType,
        ),
      );
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Could not save that file ($e). Try another file.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('Add manually')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!widget.multimedia) ...[
              CreatorCategoryDropdown(
                value: _kind,
                onChanged: (value) => setState(() => _kind = value),
              ),
              SizedBox(height: 16),
            ],
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SegmentedButton<String>(
                segments: widget.multimedia
                    ? [
                        ButtonSegment(value: 'music', label: Text('Audio')),
                        ButtonSegment(value: 'video', label: Text('Video')),
                        ButtonSegment(value: 'radio', label: Text('Radio')),
                        ButtonSegment(value: 'podcast', label: Text('Podcast')),
                        ButtonSegment(
                          value: 'streaming',
                          label: Text('Streaming'),
                        ),
                      ]
                    : [
                        ButtonSegment(
                          value: 'image',
                          label: Text(context.tr('Image')),
                        ),
                        ButtonSegment(value: 'video', label: Text('Video')),
                        ButtonSegment(
                          value: 'music',
                          label: Text(context.tr('Music')),
                        ),
                        ButtonSegment(
                          value: 'writing',
                          label: Text(context.tr('Writing')),
                        ),
                      ],
                selected: {_contentType},
                onSelectionChanged: (selection) =>
                    setState(() => _contentType = selection.single),
              ),
            ),
            const SizedBox(height: 16),
            // §408: no Medio in Multimedia.
            if (!widget.multimedia)
              DropdownButtonFormField<StudioMedium?>(
                initialValue: _medium,
                decoration: const InputDecoration(labelText: 'Medio'),
                items: [
                  const DropdownMenuItem<StudioMedium?>(
                    child: Text('Sin definir'),
                  ),
                  for (final StudioMedium medium in StudioMedium.values)
                    DropdownMenuItem(value: medium, child: Text(medium.label)),
                ],
                onChanged: (value) => setState(() => _medium = value),
              ),
            CheckboxListTile(
              title: const Text('NSFW'),
              subtitle: Text(
                context.tr('Hide this work when NSFW works are hidden'),
              ),
              value: _nsfw,
              onChanged: (value) => setState(() => _nsfw = value ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _urlController,
              decoration: InputDecoration(
                labelText: _contentType == 'image'
                    ? 'Post URL'
                    : 'Post or media URL',
                hintText: 'https://derpibooru.org/images/…',
                errorText: _error,
                border: const OutlineInputBorder(),
              ),
              keyboardType: TextInputType.url,
            ),
            const SizedBox(height: 16),
            Text(context.tr('…or pick a file from this device.')),
            if (_busy) ...[
              const SizedBox(height: 16),
              const LinearProgressIndicator(),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
        TextButton.icon(
          onPressed: _busy ? null : _pickFile,
          icon: const Icon(Icons.file_open),
          label: Text(context.tr('Pick a file')),
        ),
        FilledButton(
          onPressed: _busy ? null : _addFromUrl,
          child: Text(context.tr('Add')),
        ),
      ],
    );
  }
}
