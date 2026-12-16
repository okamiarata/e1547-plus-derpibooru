import 'dart:async';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/feed.dart';
import 'package:e1547/studio/data/links.dart';
import 'package:e1547/studio/data/note.dart' show encodeNoteImageField;
import 'package:e1547/studio/data/task6.dart' show encodeTagList;
import 'package:e1547/studio/data/useful_page.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';

/// Stores the subscribed feeds in the app's Drift database
/// (table `feeds`, created by raw SQL in
/// `lib/app/data/storage.dart` — no generated table code, same
/// pattern as `CharacterRepository`).
///
/// [version] is static on purpose: every repository instance —
/// every page — shares it, so a write from the manage page
/// refreshes every feeds page behind it.
class FeedRepository {
  FeedRepository({required this.database});

  final AppDatabase database;

  static final ValueNotifier<int> version = ValueNotifier<int>(0);

  Future<List<FeedSubscription>> all() async {
    final List<QueryRow> rows = await database
        .customSelect('SELECT * FROM feeds ORDER BY created_at ASC, id ASC')
        .get();
    final List<FeedSubscription> feeds = rows
        .map((row) => FeedSubscription.fromRow(row.data))
        .toList();
    // Reconcile the NSFW element marks with the stored
    // flags: a subscription marked NSFW before its mark
    // existed (virtual feeds like F-List Groups, phone
    // 2026-12-11: NSFW Feeds read empty although the feed
    // was marked) gains its mark here, so the NSFW
    // section and the hide-while-off filter agree.
    for (final FeedSubscription feed in feeds) {
      await _syncNsfwMark(feed);
    }
    return feeds;
  }

  /// The subscription's NSFW flag and its local element
  /// mark (`feed-source:<url>`, what the NSFW section
  /// lists) are one fact in two stores; every write keeps
  /// them together so no subscribe path can create a
  /// marked feed the NSFW section cannot see.
  Future<void> _syncNsfwMark(FeedSubscription feed) async {
    final String key = 'feed-source:${feed.url}';
    if (ContentMarks.instance.isElementNsfw(key) != feed.nsfw) {
      await ContentMarks.instance.setElementNsfw(key, feed.nsfw);
    }
  }

  /// Inserts [feed] and returns its new id. The URL is unique:
  /// inserting the same URL twice throws (the add-feed form
  /// checks first and shows "already subscribed" instead).
  Future<int> insert(FeedSubscription feed) async {
    final DateTime now = DateTime.now();
    final FeedSubscription stored = feed.copyWith(createdAt: now);
    await database.customStatement(
      'INSERT INTO feeds (url, title, category, nsfw, created_at) '
      'VALUES (?, ?, ?, ?, ?)',
      [
        stored.url,
        stored.title,
        stored.category.name,
        if (stored.nsfw) 1 else 0,
        stored.createdAt.toIso8601String(),
      ],
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    await _syncNsfwMark(stored);
    version.value++;
    return row.read<int>('id');
  }

  Future<void> update(FeedSubscription feed) async {
    final int? id = feed.id;
    if (id == null) {
      throw ArgumentError('Cannot update a feed without an id.');
    }
    await database.customStatement(
      'UPDATE feeds SET url = ?, title = ?, category = ?, nsfw = ? '
      'WHERE id = ?',
      [feed.url, feed.title, feed.category.name, if (feed.nsfw) 1 else 0, id],
    );
    await _syncNsfwMark(feed);
    version.value++;
  }

  Future<void> delete(int id) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT url FROM feeds WHERE id = ?',
          variables: [Variable.withInt(id)],
        )
        .get();
    await database.customStatement('DELETE FROM feeds WHERE id = ?', [id]);
    if (rows.isNotEmpty) {
      await ContentMarks.instance.setElementNsfw(
        'feed-source:${rows.first.read<String>('url')}',
        false,
      );
    }
    version.value++;
  }

  Future<bool> hasUrl(String url) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT id FROM feeds WHERE url = ?',
          variables: [Variable.withString(url)],
        )
        .get();
    return rows.isNotEmpty;
  }
}

/// Stores the Useful Pages list in the app's Drift database
/// (table `useful_pages`, schema v18 — same raw-SQL pattern as
/// `FeedRepository`). The list starts empty: no seed entries.
class UsefulPagesRepository {
  UsefulPagesRepository({required this.database});

  final AppDatabase database;

  static final ValueNotifier<int> version = ValueNotifier<int>(0);

  Future<List<UsefulPage>> all() async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM useful_pages ORDER BY created_at ASC, id ASC',
        )
        .get();
    return rows.map((row) => UsefulPage.fromRow(row.data)).toList();
  }

  /// Inserts [page] and returns its new id.
  Future<int> insert(UsefulPage page) async {
    final DateTime now = DateTime.now();
    final UsefulPage stored = page.copyWith(createdAt: now);
    await database.customStatement(
      'INSERT INTO useful_pages (title, url, category, description, '
      'tags, custom_category, section_kind, section_name, audience, '
      'nsfw, icon, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        stored.title,
        stored.url,
        stored.category.name,
        stored.description,
        encodeTagList(stored.tags),
        stored.customCategory,
        stored.sectionKind.name,
        stored.sectionName,
        stored.audience.name,
        if (stored.nsfw) 1 else 0,
        encodeNoteImageField(stored.icon),
        stored.createdAt.toIso8601String(),
      ],
    );
    final QueryRow row = await database
        .customSelect('SELECT last_insert_rowid() AS id')
        .getSingle();
    version.value++;
    return row.read<int>('id');
  }

  Future<void> update(UsefulPage page) async {
    final int? id = page.id;
    if (id == null) {
      throw ArgumentError('Cannot update a useful page without an id.');
    }
    await database.customStatement(
      'UPDATE useful_pages SET title = ?, url = ?, category = ?, '
      'description = ?, tags = ?, custom_category = ?, '
      'section_kind = ?, section_name = ?, audience = ?, nsfw = ?, '
      'icon = ? WHERE id = ?',
      [
        page.title,
        page.url,
        page.category.name,
        page.description,
        encodeTagList(page.tags),
        page.customCategory,
        page.sectionKind.name,
        page.sectionName,
        page.audience.name,
        if (page.nsfw) 1 else 0,
        encodeNoteImageField(page.icon),
        id,
      ],
    );
    version.value++;
  }

  Future<void> delete(int id) async {
    await database.customStatement('DELETE FROM useful_pages WHERE id = ?', [
      id,
    ]);
    version.value++;
  }
}

/// One subscribed gallery tag on one source, for New Submissions
/// (dedicated build 3, Part 3): the tag follows of type `update`
/// or `notify` (the same tags the viewer Timeline shows, see
/// `useTimelineTags`), across ALL saved identities — not just the
/// active source. `addToFeed` is the per-tag toggle: OFF by
/// default, the tag's posts show only in New Submissions; ON,
/// they also appear in the main Feeds stream (see
/// `TagSubscriptionRepository` and `tagPostToFeedItem`).
@immutable
class TagSubscription {
  const TagSubscription({
    required this.identityId,
    required this.host,
    required this.tag,
    required this.type,
    this.addToFeed = false,
  });

  /// The identity (gallery source) the tag is followed on.
  final int identityId;

  /// The identity's host URL (e.g. `https://derpibooru.org`).
  final String host;

  /// The followed tag (single tag, no spaces — see `byTags`).
  final String tag;

  final FollowType type;

  /// True when the tag's posts also belong in the main feed.
  final bool addToFeed;
}

/// Stores the per-tag "add to feed" toggle in the app's Drift
/// database (table `tag_feed_settings`, schema v25 — same raw-SQL
/// pattern as `FeedRepository`). The subscriptions themselves are
/// the follows: this repository only reads them (joined across
/// `follows_table`, `follows_identities_table` and
/// `identities_table`) and stores the toggle.
///
/// [version] is static on purpose, like `FeedRepository.version`:
/// a toggle change in the manage page refreshes the New
/// Submissions page and the main feed behind it.
class TagSubscriptionRepository {
  TagSubscriptionRepository({required this.database});

  final AppDatabase database;

  static final ValueNotifier<int> version = ValueNotifier<int>(0);

  /// All subscribed tags (follows of type `update` or `notify`)
  /// on every source, with their toggle — host, then tag order.
  /// A follow whose identity was removed never appears (the
  /// join drops it); a tag followed on two sources appears once
  /// per source, each with its own toggle.
  Future<List<TagSubscription>> all() async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT i.id AS identity_id, i.host AS host, '
          'f.tags AS tag, f.type AS type, '
          'COALESCE(s.add_to_feed, 0) AS add_to_feed '
          'FROM follows_table f '
          'JOIN follows_identities_table fi ON fi.follow = f.id '
          'JOIN identities_table i ON i.id = fi.identity '
          'LEFT JOIN tag_feed_settings s ON s.identity = i.id '
          'AND s.tag = f.tags '
          "WHERE f.type IN ('update', 'notify') "
          'ORDER BY i.host ASC, f.tags ASC',
        )
        .get();
    return rows.map((row) {
      final String typeName = row.read<String>('type');
      return TagSubscription(
        identityId: row.read<int>('identity_id'),
        host: row.read<String>('host'),
        tag: row.read<String>('tag'),
        type: FollowType.values.asNameMap()[typeName] ?? FollowType.update,
        addToFeed: row.read<int>('add_to_feed') != 0,
      );
    }).toList();
  }

  /// The subscribed tags whose toggle is ON: the only ones whose
  /// posts belong in the main feed.
  Future<List<TagSubscription>> addToFeed() async {
    final List<TagSubscription> subscriptions = await all();
    return subscriptions.where((s) => s.addToFeed).toList();
  }

  /// The toggle of one tag on one source: false when never set
  /// (no row yet — the default is OFF).
  Future<bool> isAddToFeed({
    required int identityId,
    required String tag,
  }) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT add_to_feed FROM tag_feed_settings '
          'WHERE identity = ? AND tag = ?',
          variables: [Variable.withInt(identityId), Variable.withString(tag)],
        )
        .get();
    if (rows.isEmpty) return false;
    return rows.single.read<int>('add_to_feed') != 0;
  }

  /// Sets the toggle of one tag on one source (upsert — a tag
  /// with no row yet gets one). The row is keyed by identity +
  /// tag, not by the follow row, so the toggle survives an
  /// unsubscribe + resubscribe.
  Future<void> setAddToFeed({
    required int identityId,
    required String tag,
    required bool value,
  }) async {
    final int stored = value ? 1 : 0;
    await database.customStatement(
      'INSERT INTO tag_feed_settings (identity, tag, add_to_feed) '
      'VALUES (?, ?, ?) ON CONFLICT(identity, tag) DO UPDATE SET '
      'add_to_feed = excluded.add_to_feed',
      [identityId, tag, stored],
    );
    version.value++;
  }
}

/// The virtual URL of the tag-posts feed in the main Feeds
/// stream (see [tagFeedSubscription]): not a fetchable URL —
/// `FeedsPage` loads it through [NewSubmissionsSource] instead
/// of `FeedClient`, like the FurAffinity feed.
const String tagFeedUrl = 'tagfeed://subscriptions';

/// The title of the tag-posts feed subscription and of its
/// section in the source filter.
const String tagFeedTitle = 'Tag subscriptions';

/// The tag-posts feed subscription: the virtual URL, the title,
/// category `FeedCategory.general` (the `FeedSubscription`
/// default — a general-interest feed, the category chips list
/// it like any feed).
FeedSubscription tagFeedSubscription() =>
    FeedSubscription(url: tagFeedUrl, title: tagFeedTitle);

/// The bare host name of an identity host URL: scheme, `www.`
/// and path stripped, lowercased — the part the post page URL
/// is built from.
String _tagPostHost(String host) {
  String name = host.trim().toLowerCase();
  if (name.startsWith('https://')) {
    name = name.substring('https://'.length);
  } else if (name.startsWith('http://')) {
    name = name.substring('http://'.length);
  }
  if (name.startsWith('www.')) name = name.substring('www.'.length);
  final int slash = name.indexOf('/');
  if (slash >= 0) name = name.substring(0, slash);
  return name;
}

/// The gallery post page URL of a post id on [host] (an identity
/// host URL, e.g. `https://derpibooru.org`): Philomena
/// `…/images/<id>`, FurAffinity `…/view/<id>/`, Twitter
/// `…/i/status/<id>`, anything else `…/posts/<id>` (e621 family,
/// Yerf). The result round-trips through the publication-link
/// parser for the supported kinds, so a tap on the item resolves
/// to the in-app gallery detail.
String tagPostUrl(String host, int id) {
  if (isPhilomenaHost(host)) {
    return 'https://${_tagPostHost(host)}/images/$id';
  }
  if (isFurAffinityHost(host)) {
    return 'https://www.furaffinity.net/view/$id/';
  }
  if (isTwitterHost(host)) {
    return 'https://x.com/i/status/$id';
  }
  if (isBlueskyHost(host)) {
    // The numeric id is a hash and carries no handle/rkey; the
    // canonical URL comes from the post itself (see
    // [tagPostToFeedItem]).
    return blueskyPostRefForId(id)?.webUrl ?? 'https://bsky.app/';
  }
  if (isPixivHost(host)) {
    return pixivArtworkUrl(pixivDecodePagePostId(id)?.illustId ?? id);
  }
  if (isRedditHost(host)) {
    return redditPostUrl(
      redditBase36Id(redditDecodeGalleryPagePostId(id)?.parentId ?? id),
    );
  }
  if (isAnthroArtHost(host)) {
    return anthroArtPostUrl(id);
  }
  if (isFursuitDbHost(host)) {
    return fursuitDbSuitUrl(fursuitDbDecodeChildPostId(id)?.suitId ?? id);
  }
  if (isTailspaceHost(host)) {
    final int comicId = tailspaceDecodeChildPostId(id)?.comicId ?? id;
    return tailspaceComicUrlForId(comicId) ??
        tailspaceComicUrlForId(id) ??
        'https://tailspace.com/browse';
  }
  if (isFurPicHost(host)) {
    final String? snowflake = furPicSnowflakeForId(id);
    return snowflake == null
        ? 'https://furpic.net/drawings'
        : furPicPictureUrl(snowflake);
  }
  final CustomHostSource? customHost = customHostGallerySourceForHost(host);
  if (customHost != null) {
    return customHostPostUrlForId(id) ?? customHostBrowseUrl(customHost);
  }
  if (isWildDreamHost(host)) {
    return wildDreamPostUrl(id);
  }
  if (isSoFurryHost(host)) {
    final SoFurryPostRef? ref = soFurryPostRefForId(id);
    return ref == null
        ? 'https://sofurry.com/browse'
        : soFurryPostUrl(ref.submissionId);
  }
  return 'https://${_tagPostHost(host)}/posts/$id';
}

/// The origin URL of a gallery source (for the feed icon):
/// `https://<host>`, so `FeedSourceIcon` shows the source's
/// favicon for the item.
String tagPostOrigin(String host) => 'https://${_tagPostHost(host)}';

/// A gallery post as a main-feed item (the same shape as the
/// FurAffinity feed conversion): the post description as title
/// (`Post <id>` when empty), the post page link, the author as
/// summary, the sample as image, the post date (so the merged
/// stream orders it chronologically), and the source name +
/// origin as feed title + URL (so the card header shows the
/// source's icon + name). No tags: a post's full tag list would
/// flood the card with chips.
FeedItem tagPostToFeedItem(Post post, Identity identity) {
  final String title = post.description.trim();
  final String? author = post.uploaderName;
  return FeedItem(
    title: title.isEmpty ? 'Post ${post.id}' : title,
    link: postPageUrl(post: post, host: identity.host),
    summary: author == null || author.isEmpty ? null : 'by $author',
    imageUrl: post.sample ?? post.preview ?? post.file,
    published: post.createdAt,
    feedTitle: linkToDisplay(identity.host),
    feedUrl: tagPostOrigin(identity.host),
  );
}

/// One post of New Submissions: the post and the source it came
/// from (the identity carries the host for the header icon +
/// name, and the post's own client for the detail page).
typedef SourcedPost = ({Post post, Identity identity});

/// One New Submissions load: the merged posts, and the per-source
/// errors (host display name -> message) — one dead source must
/// not hide the others, like the Feeds page's error cards.
class NewSubmissionsLoad {
  const NewSubmissionsLoad({required this.posts, this.errors = const {}});

  final List<SourcedPost> posts;

  final Map<String, String> errors;
}

/// Fetches gallery posts by subscribed tag, one identity at a
/// time. The production fetch reuses the active client's posts
/// when the identity is the active one and builds a throwaway
/// [PostClient] for the other identities (the same pattern as
/// the FurAffinity feed source): the throwaway carries the
/// identity's stored session and the shared query cache, and
/// this source owns its Dio (dispose closes it).
typedef TagPostsFetcher =
    Future<List<Post>> Function({
      required Identity identity,
      required List<String> tags,
      required int page,
    });

/// §235: read-only sources never join Gallery Favourites —
/// they cannot hold favourites in the app, so asking them only
/// painted "favorites are not read in the app" error cards
/// (Artist Alley, Commissions.gg, YCH.Commishes…). Mirrors
/// `supportsPostFavorite`: Tailspace stays in (its like/save
/// is implemented), every Custom Host gallery stays out.
bool galleryFavouritesIncludesHost(
  String host, {
  Map<String, String>? headers,
}) =>
    // §355: exactly the sources with a real Favourites
    // section; read-only sources are never asked, and a
    // Dev Tools source joins only with an assigned
    // favourites/like endpoint.
    sourceHasFavouritesSection(host, headers: headers);

class NewSubmissionsSource {
  NewSubmissionsSource({
    required this.storage,
    required this.subscriptions,
    required this.identities,
    this.activeClient,
    this.fetcher,
  });

  final AppStorage storage;

  final TagSubscriptionRepository subscriptions;

  final IdentityRepository identities;

  /// The active client, when the tree provides one: its posts
  /// are reused for the active identity instead of building a
  /// throwaway client for it. Null in a bare context (tests
  /// without a client) — every identity then gets a throwaway.
  final Client? activeClient;

  /// Test seam: answers instead of the live post clients.
  /// Production passes nothing and fetches through the clients
  /// (see [_defaultFetcher]).
  final TagPostsFetcher? fetcher;

  final Map<int, PostClient> _postClients = {};

  final List<Dio> _ownedDios = [];

  void dispose() {
    for (final Dio dio in _ownedDios) {
      dio.close();
    }
    _ownedDios.clear();
    _postClients.clear();
  }

  /// One page of the new submissions, newest first: page 1 of
  /// every subscribed tag on every source, merged by post date
  /// (ties break by post id, then host, so the order is stable
  /// across refreshes). Further pages fetch the next page of
  /// every source the same way. A source whose fetch fails
  /// contributes its error instead of its posts — the other
  /// sources still show.
  ///
  /// [addToFeedOnly] narrows to the tags whose toggle is ON:
  /// the main feed's load (see `FeedsPage`). [onlyIdentityId]
  /// narrows to one source's subscriptions: the Gallery-mode
  /// New Submissions (task 12), which shows the active source
  /// only — the Feeds New Submissions/Timeline keep every
  /// source. Both narrowings compose.
  Future<NewSubmissionsLoad> fetchPage(
    int page, {
    bool addToFeedOnly = false,
    int? onlyIdentityId,
    bool Function(Identity identity)? includeIdentity,
    void Function(NewSubmissionsLoad load)? onPartial,
    Duration sourceTimeout = const Duration(seconds: 25),
    // §552/§553: Multimedia New Submissions/Timeline (null
    // musicOnly = both tabs) and the per-source Music/Video
    // Subscriptions mode (musicOnly set). Each identity is
    // asked only for the media it can hold, with its
    // server-side type query appended to every subscribed
    // tag; errors are keyed per tab (`host • Music`).
    bool multimediaMedia = false,
    bool? multimediaMusicOnly,
  }) async {
    final List<TagSubscription> subscribed = addToFeedOnly
        ? await subscriptions.addToFeed()
        : await subscriptions.all();
    final List<TagSubscription> all = onlyIdentityId == null
        ? subscribed
        : subscribed.where((s) => s.identityId == onlyIdentityId).toList();
    if (all.isEmpty) return const NewSubmissionsLoad(posts: []);
    final List<Identity> known = await identities.all();
    final Map<int, Identity> byId = {
      for (final Identity identity in known) identity.id: identity,
    };
    final Map<int, List<String>> tagsByIdentity = {};
    for (final TagSubscription subscription in all) {
      // A subscription whose identity is gone (removed without
      // the trigger firing, or a stale row) is skipped — it has
      // no client to fetch with.
      if (!byId.containsKey(subscription.identityId)) continue;
      // Gallery Favourites capture: Multimedia never consults sources without
      // audio/video, so they cannot error there either.
      if (includeIdentity != null &&
          !includeIdentity(byId[subscription.identityId]!)) {
        continue;
      }
      tagsByIdentity
          .putIfAbsent(subscription.identityId, () => [])
          .add(subscription.tag);
    }
    final TagPostsFetcher fetch = fetcher ?? _defaultFetcher;
    final List<SourcedPost> posts = [];
    final Map<String, String> errors = {};

    NewSubmissionsLoad snapshot() {
      final Set<String> seen = {};
      final List<SourcedPost> merged =
          [
            for (final SourcedPost item in posts)
              if (seen.add('${item.identity.host}:${item.post.id}')) item,
          ]..sort((a, b) {
            final int byDate = b.post.createdAt.compareTo(a.post.createdAt);
            if (byDate != 0) return byDate;
            final int byId = b.post.id.compareTo(a.post.id);
            if (byId != 0) return byId;
            return a.identity.host.compareTo(b.identity.host);
          });
      return NewSubmissionsLoad(
        posts: merged,
        errors: Map<String, String>.of(errors),
      );
    }

    // §153: each source has a deadline and paints as it
    // lands — one hung source used to keep the whole page
    // on the spinner, hiding every source that had loaded.
    await Future.wait(
      tagsByIdentity.entries.map((entry) async {
        final Identity identity = byId[entry.key]!;
        // §552/§553: one ask per media kind this source can
        // hold; a plain load asks once with the tags as-is.
        final List<({bool? music, List<String> tags})> asks = multimediaMedia
            ? [
                for (final media in multimediaMediaQueries(
                  identity.host,
                  headers: identity.headers,
                  musicOnly: multimediaMusicOnly,
                ))
                  (
                    music: media.music,
                    tags: [
                      for (final String tag in entry.value)
                        media.query.isEmpty ? tag : '$tag ${media.query}',
                    ],
                  ),
              ]
            : [(music: null, tags: entry.value)];
        for (final ask in asks) {
          final String errorKey = ask.music == null
              ? linkToDisplay(identity.host)
              : '${linkToDisplay(identity.host)} • '
                    '${ask.music! ? 'Music' : 'Video'}';
          try {
            // No server type filter (Weasyl music, Bluesky/
            // Weasyl video): page deeper so the local media
            // filter has something to find.
            final bool deepPage =
                multimediaMedia &&
                multimediaGalleryTypeQuery(
                  identity.host,
                  music: ask.music ?? true,
                ).isEmpty;
            for (
              int atPage = page;
              atPage <= page + (deepPage ? 2 : 0);
              atPage++
            ) {
              final List<Post> fetched = await fetch(
                identity: identity,
                tags: ask.tags,
                page: atPage,
              ).timeout(sourceTimeout);
              for (final Post post in fetched) {
                posts.add((post: post, identity: identity));
              }
              if (fetched.isEmpty) break;
            }
          } on TimeoutException {
            errors[errorKey] =
                'Took too long to answer. Check your connection '
                'and try again.';
          } on Object catch (error) {
            errors[errorKey] = error.toString();
          }
          onPartial?.call(snapshot());
        }
      }),
    );
    return snapshot();
  }

  /// §227 Gallery Favourites: every liked post of every
  /// Gallery source, merged newest first in the same grid as
  /// New Submissions. Each identity with a username is asked
  /// for its own favourites through the source's normal
  /// `fav:<username>` search (the same query the per-source
  /// Favorites page opens); anonymous identities have no
  /// favourites to ask for and are skipped. A source that
  /// cannot serve favourites contributes its error card, the
  /// others still show; partial results paint as they land.
  Future<NewSubmissionsLoad> fetchFavouritesPage(
    int page, {
    void Function(NewSubmissionsLoad load)? onPartial,
    Duration sourceTimeout = const Duration(seconds: 25),
    bool Function(Identity identity)? includeIdentity,
    String querySuffix = '',
    // §552/§553: Multimedia Favourites ask each source only
    // for the media it can hold, fav query + type query.
    bool multimediaMedia = false,
    bool? multimediaMusicOnly,
  }) async {
    final List<Identity> accounts = (await identities.all())
        .where(
          (identity) =>
              identity.username != null &&
              identity.username!.isNotEmpty &&
              // §235: read-only sources are not asked at all.
              galleryFavouritesIncludesHost(
                identity.host,
                headers: identity.headers,
              ) &&
              (includeIdentity?.call(identity) ?? true),
        )
        .toList();
    if (accounts.isEmpty) return const NewSubmissionsLoad(posts: []);
    final List<SourcedPost> posts = [];
    final Map<String, String> errors = {};
    NewSubmissionsLoad snapshot() {
      final Set<String> seen = {};
      final List<SourcedPost> merged =
          [
            for (final SourcedPost item in posts)
              if (seen.add('${item.identity.host}:${item.post.id}')) item,
          ]..sort((a, b) {
            final int byDate = b.post.createdAt.compareTo(a.post.createdAt);
            if (byDate != 0) return byDate;
            final int byId = b.post.id.compareTo(a.post.id);
            if (byId != 0) return byId;
            return a.identity.host.compareTo(b.identity.host);
          });
      return NewSubmissionsLoad(
        posts: merged,
        errors: Map<String, String>.of(errors),
      );
    }

    await Future.wait(
      accounts.map((identity) async {
        final List<({bool? music, String suffix})> asks = multimediaMedia
            ? [
                for (final media in multimediaMediaQueries(
                  identity.host,
                  headers: identity.headers,
                  musicOnly: multimediaMusicOnly,
                ))
                  (music: media.music, suffix: media.query),
              ]
            : [(music: null, suffix: querySuffix)];
        for (final ask in asks) {
          final String errorKey = ask.music == null
              ? linkToDisplay(identity.host)
              : '${linkToDisplay(identity.host)} • '
                    '${ask.music! ? 'Music' : 'Video'}';
          try {
            final bool deepPage =
                multimediaMedia &&
                multimediaGalleryTypeQuery(
                  identity.host,
                  music: ask.music ?? true,
                ).isEmpty;
            for (
              int atPage = page;
              atPage <= page + (deepPage ? 2 : 0);
              atPage++
            ) {
              final List<Post> fetched = await _favouritesFetcher(
                identity: identity,
                page: atPage,
                querySuffix: ask.suffix,
              ).timeout(sourceTimeout);
              for (final Post post in fetched) {
                posts.add((post: post, identity: identity));
              }
              if (fetched.isEmpty) break;
            }
          } on TimeoutException {
            errors[errorKey] =
                'Took too long to answer. Check your connection '
                'and try again.';
          } on Object catch (error) {
            errors[errorKey] = error.toString();
          }
          onPartial?.call(snapshot());
        }
      }),
    );
    return snapshot();
  }

  /// Whether any Gallery identity has a username whose
  /// favourites §227 can ask for.
  Future<bool> hasFavouriteAccounts() async => (await identities.all()).any(
    (identity) =>
        identity.username != null &&
        identity.username!.isNotEmpty &&
        galleryFavouritesIncludesHost(identity.host, headers: identity.headers),
  );

  /// §236: the saved identity behind an error card's host key
  /// (the display form of its host), so "Sign in" can open
  /// that account's Edit account page. A named identity wins
  /// over an anonymous one on the same host.
  Future<Identity?> identityForErrorHost(String hostKey) async {
    final List<Identity> matches = (await identities.all())
        .where(
          (identity) =>
              identity.host == hostKey ||
              linkToDisplay(identity.host) == hostKey,
        )
        .toList();
    if (matches.isEmpty) return null;
    for (final Identity identity in matches) {
      if (identity.username != null && identity.username!.isNotEmpty) {
        return identity;
      }
    }
    return matches.first;
  }

  Future<List<Post>> _favouritesFetcher({
    required Identity identity,
    required int page,
    String querySuffix = '',
  }) {
    // The test seam answers favourites too, with the fav query
    // as its single tag; production searches it directly
    // (byTags drops fav: as a filter metatag, §224).
    if (fetcher != null) {
      return fetcher!(
        identity: identity,
        tags: [
          'fav:${identity.username}${querySuffix.isEmpty ? '' : ' $querySuffix'}',
        ],
        page: page,
      );
    }
    return _postClientFor(identity).page(
      page: page,
      query: {
        'tags':
            'fav:${identity.username}'
            '${querySuffix.isEmpty ? '' : ' $querySuffix'}',
      },
    );
  }

  /// Whether any subscribed tag has its toggle ON: the main
  /// feed's load asks first, so the virtual tag feed stays out
  /// of the stream entirely when nothing is toggled on.
  Future<bool> hasAddToFeedTags() async =>
      (await subscriptions.addToFeed()).isNotEmpty;

  /// The main feed's tag items: page 1 of the ON-toggle tags
  /// only, as feed items — the `FeedsPage` load merges them
  /// into its stream under the virtual tag feed.
  Future<List<FeedItem>> fetchFeedItems() async {
    final NewSubmissionsLoad load = await fetchPage(1, addToFeedOnly: true);
    return load.posts
        .map((item) => tagPostToFeedItem(item.post, item.identity))
        .toList();
  }

  /// §442: one Gallery source's Multimedia results for an
  /// explicit query (New/Hot/Follows). The page filters to
  /// the section's media type, NSFW and prohibited rules.
  Future<List<Post>> fetchIdentityTags({
    required Identity identity,
    required String tags,
    required int page,
  }) {
    if (fetcher != null) {
      return fetcher!(identity: identity, tags: [tags], page: page);
    }
    return _postClientFor(identity).page(page: page, query: {'tags': tags});
  }

  Future<List<Post>> fetchIdentityFollows({
    required Identity identity,
    required int page,
    // §552/§553: the Multimedia per-source Follows mode
    // appends its server-side type query when the follows
    // listing is a tag search.
    String tagsSuffix = '',
  }) async {
    final FollowedSection section = followedSectionForHost(identity.host);
    if (!section.visible) return const [];
    if (fetcher != null) {
      return fetcher!(
        identity: identity,
        tags: [section.tags ?? ''],
        page: page,
      );
    }
    if (section.tags == null) {
      return _postClientFor(identity).furAffinityHomeFeed(page: page);
    }
    return fetchIdentityTags(
      identity: identity,
      tags: tagsSuffix.isEmpty ? section.tags! : '${section.tags} $tagsSuffix',
      page: page,
    );
  }

  Future<List<Post>> _defaultFetcher({
    required Identity identity,
    required List<String> tags,
    required int page,
  }) => _postClientFor(identity).byTags(tags: tags, page: page);

  /// The post client for [identity]: the active client's posts
  /// when it is the active identity, else a cached throwaway
  /// client bound to the identity (see the class doc).
  /// [PostClient] never reads traits, so the throwaway carries
  /// default ones.
  PostClient _postClientFor(Identity identity) {
    if (activeClient != null && activeClient!.identity.id == identity.id) {
      return activeClient!.posts;
    }
    final PostClient? cached = _postClients[identity.id];
    if (cached != null) return cached;
    final Dio dio = createDefaultDio(
      identity,
      queryCache: storage.queryCache,
      onHeadersChanged: (headers) {
        // Persist rotated session cookies / refreshed Bluesky
        // tokens for this throwaway identity, never the active
        // one (the active identity reuses the active client).
        unawaited(
          identities.getOrNull(identity.id).then((current) async {
            if (current != null) {
              await identities.replace(current.copyWith(headers: headers));
            }
          }),
        );
      },
    );
    final PostClient posts = PostClient(
      dio: dio,
      pools: PoolClient(dio: dio, identity: identity),
      traits: ValueNotifier(
        Traits(
          id: identity.id,
          userId: null,
          denylist: const [],
          homeTags: '',
          avatar: null,
          perPage: null,
        ),
      ),
      identity: identity,
      blueskySession: BlueskySessionStore(
        headers: identity.headers,
        onHeadersChanged: (headers) {
          unawaited(
            identities.getOrNull(identity.id).then((current) async {
              if (current != null) {
                await identities.replace(current.copyWith(headers: headers));
              }
            }),
          );
        },
      ),
    );
    _postClients[identity.id] = posts;
    _ownedDios.add(dio);
    return posts;
  }
}
