import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/feed.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';

/// The FurAffinity feed, in-app, FAFeed-style — the watched-users
/// submissions stream as a recommended feed (phase 2, Part B).
///
/// FurAffinity has no API and no RSS for this: the feed is derived
/// from the watched-submissions home feed (`/msg/submissions/
/// new@72`, the same page the gallery's home feed reads through
/// [PostClient.furAffinityHomeFeed]). The home feed IS the
/// watched-users stream, so no per-user gallery scan is needed —
/// the per-author cursors are derived from the home feed itself:
///
/// - One cursor per watched author: the highest submission id seen
///   for that author (`last_id` in `fa_feed_state`, schema v24).
/// - An item is NEW when its id is above its author's cursor
///   (FAFeed's `takeNew` semantics).
/// - A first scan for an author (no cursor yet) seeds ONLY the
///   newest [FurAffinityFeedSource.seedPerAuthor] items of that
///   author — the rest of their backlog stays out of the feed.
/// - A refresh walks the home feed (page 1..k) until a page
///   contributes no new item, then stops: everything below is
///   older than the cursors. Refresh shows new items only.
///
/// Two honest limits of the home-feed derivation (no per-user
/// gallery scan): a rarely-posting watched author whose newest
/// submission sits below the stop page after a long refresh gap
/// is missed until they post again (their next post lands at the
/// top and seeds then), and the walk is capped at
/// [FurAffinityFeedSource.maxWalkPages] home pages per refresh —
/// a flood of 720+ newer submissions in one gap hides the rest
/// until the next refresh. If Okami hits either, the fallback is
/// the FAFeed gallery model: parse `/watchlist/` and scan each
/// watched user's gallery page 1 (capped at 60 users per refresh,
/// rotating the window).
///
/// The feed is a virtual subscription: url [furAffinityFeedUrl]
/// (never fetched as RSS — `FeedsPage` branches on it), title
/// 'FurAffinity', category `FeedCategory.general`. Its items are
/// never stored — only the cursors are (table `fa_feed_state`).
/// Items carry the submission date encoded in the list
/// thumbnail URL (`<id>@200-<unix>.jpg` — the same timestamp the
/// submission page serves as its Posted `data-time`, verified
/// against the view fixture), so cards show a real date and the
/// merged stream orders chronologically; the submission-id
/// tiebreak in `feeds.dart` only covers thumbs without one. Liking / quick-save works exactly
/// like RSS items: the mark key is the submission link.

/// The virtual URL of the FurAffinity feed subscription. It is
/// not a fetchable URL: the Feeds page branches on it and loads
/// through [FurAffinityFeedSource] instead of `FeedClient`.
const String furAffinityFeedUrl = 'furaffinity://feed';

/// The title of the FurAffinity feed subscription and of its items.
const String furAffinityFeedTitle = 'FurAffinity';

/// The FurAffinity feed subscription: the virtual URL, the title,
/// category `FeedCategory.general` (the `FeedSubscription`
/// default — a general-interest feed, the category chips list it
/// like any feed).
FeedSubscription furAffinityFeedSubscription() =>
    FeedSubscription(url: furAffinityFeedUrl, title: furAffinityFeedTitle);

/// The submission page URL of a FurAffinity post id. Verified
/// against the link parsing in `post_link.dart` (which reads
/// `…/view/<id>`) and `PostClient.get` (`GET /view/$id`).
String furAffinitySubmissionUrl(int id) =>
    'https://www.furaffinity.net/view/$id/';

/// The submission id of a FurAffinity item link
/// (`https://www.furaffinity.net/view/<id>/`), or null when the
/// link is not one. The merged Feeds stream orders undated
/// FurAffinity items by this id, newest first.
int? furAffinitySubmissionIdFromLink(String link) {
  final RegExpMatch? match = RegExp(
    r'furaffinity\.net/view/(\d+)/?',
  ).firstMatch(link);
  if (match == null) return null;
  return int.tryParse(match.group(1)!);
}

/// A list thumbnail upscaled the FAFeed way: list figures carry
/// the `@200` thumb (`//t.furaffinity.net/<id>@200-<ts>.jpg`),
/// the `@600` variant is the same file at a larger size. A URL
/// without the `@200-` marker is returned as-is.
String furAffinityUpscaleThumbnail(String url) =>
    url.replaceFirst('@200-', '@600-');

/// A FurAffinity list post as a feed item: the submission title,
/// the submission page link, the `@600` thumbnail, the date
/// encoded in that thumbnail (see [furAffinityThumbnailDate]),
/// kind `article`, no tags (figures carry none). The summary
/// names the author: the card shows no author otherwise.
FeedItem furAffinityPostToFeedItem(Post post) {
  final String title = post.description.trim();
  final String? author = post.uploaderName;
  return FeedItem(
    title: title.isEmpty ? 'FurAffinity submission ${post.id}' : title,
    link: furAffinitySubmissionUrl(post.id),
    summary: author == null || author.isEmpty ? null : 'by $author',
    imageUrl: post.sample == null
        ? null
        : furAffinityUpscaleThumbnail(post.sample!),
    published: post.createdAt.millisecondsSinceEpoch > 0
        ? post.createdAt
        : furAffinityThumbnailDate(post.sample ?? post.preview),
    feedTitle: furAffinityFeedTitle,
    feedUrl: furAffinityFeedUrl,
  );
}

/// §329 a recent watched-artist journal as a feed Card: title,
/// exact journal link, author row with avatar, date and NSFW
/// mark from the row rating. Opening follows the feed reader
/// to the exact journal page.
FeedItem furAffinityJournalToFeedItem(FurAffinityJournal journal) {
  return FeedItem(
    title: journal.title,
    link: 'https://www.furaffinity.net/journal/${journal.id}/',
    summary: 'Journal by ${journal.displayName}',
    published: journal.published,
    tags: const ['journal'],
    nsfw: journal.rating != 's',
    feedTitle: furAffinityFeedTitle,
    feedUrl: furAffinityFeedUrl,
    authorName: journal.displayName,
    authorAvatarUrl: furAffinityAvatarUrl(journal.username),
    authorUrl: 'https://www.furaffinity.net/user/${journal.username}/',
  );
}

/// The per-author cursors of the FurAffinity feed (table
/// `fa_feed_state`, schema v24 — same raw-SQL pattern as
/// `FeedRepository`): one row per watched author, `last_id` the
/// highest submission id seen for them.
class FurAffinityFeedRepository {
  FurAffinityFeedRepository({required this.database});

  final AppDatabase database;

  /// All cursors: author name -> highest seen submission id.
  Future<Map<String, int>> cursors() async {
    final List<QueryRow> rows = await database
        .customSelect('SELECT user, last_id FROM fa_feed_state')
        .get();
    return {
      for (final QueryRow row in rows)
        row.read<String>('user'): row.read<int>('last_id'),
    };
  }

  /// One author's cursor, or 0 when never seen (first scan).
  Future<int> cursorFor(String user) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT last_id FROM fa_feed_state WHERE user = ?',
          variables: [Variable.withString(user)],
        )
        .get();
    if (rows.isEmpty) return 0;
    return rows.single.read<int>('last_id');
  }

  /// Advances cursors: each entry is upserted (a new author gets
  /// a row, a known one moves forward). Callers only pass ids
  /// above the stored cursor.
  Future<void> setCursors(Map<String, int> cursors) async {
    final String now = DateTime.now().toIso8601String();
    for (final MapEntry<String, int> cursor in cursors.entries) {
      await database.customStatement(
        'INSERT INTO fa_feed_state (user, last_id, updated_at) '
        'VALUES (?, ?, ?) ON CONFLICT(user) DO UPDATE SET '
        'last_id = excluded.last_id, updated_at = excluded.updated_at',
        [cursor.key, cursor.value, now],
      );
    }
  }

  /// Drops every cursor (tests, and a full feed reset).
  Future<void> clear() async {
    await database.customStatement('DELETE FROM fa_feed_state');
  }
}

/// The FurAffinity feed source: walks the watched-submissions home
/// feed through [posts] and returns the new items, newest first
/// by submission id.
///
/// - [refresh] is the Feeds page's load: new items only, cursors
///   advanced to the max id seen per author.
/// - [fetchPage] pages forward: page 1 is [refresh]; further
///   pages continue walking the home pager past the refresh walk
///   (older sid windows), deduped against everything this source
///   already returned.
///
/// Dedup reuses [PostClient.dedupeFaPosts] (the phase-1 gallery
/// fix helper) — one dedup concept, not a second one. The source
/// never swallows a signed-out state: [posts] throws
/// [UnsupportedError] ("not signed in" / "needs a website
/// session") and that error reaches the Feeds page as the feed's
/// error card, never as a silent empty feed.
class FurAffinityFeedSource {
  FurAffinityFeedSource({
    required this.posts,
    required this.repository,
    this.maxWalkPages = 10,
    Dio? ownedDio,
  }) : _ownedDio = ownedDio;

  /// How many items a first scan seeds per author (FAFeed's
  /// `SEED_PER_USER`): only the newest few, never the backlog.
  static const int seedPerAuthor = 3;

  /// The FurAffinity post client this source walks the home feed
  /// with (see [furAffinityFeedSource]).
  final PostClient posts;

  /// The cursor store.
  final FurAffinityFeedRepository repository;

  /// The most home-feed pages one [refresh] walks, even when
  /// every page still carries new items (a flood cap — see the
  /// file doc).
  final int maxWalkPages;

  /// The Dio this source owns (the throwaway client built for a
  /// non-active FurAffinity identity): closed by [dispose]. Null
  /// when [posts] is the active client's (never closed here).
  final Dio? _ownedDio;

  /// The last home-feed page [refresh] walked, so [fetchPage]
  /// continues past it instead of re-walking the same windows.
  int _lastWalkPage = 0;

  /// Submission ids this source already returned (refresh +
  /// forward pages), for the [fetchPage] dedup.
  final Set<int> _pageSeenIds = {};

  void dispose() {
    _ownedDio?.close();
  }

  /// The new items since the last refresh, newest first by id.
  /// First scans seed [seedPerAuthor] items per author; cursors
  /// advance to the max id seen per author.
  Future<List<FeedItem>> refresh() async {
    final Map<String, int> cursors = await repository.cursors();
    final Set<int> seen = {};
    final Map<String, int> advanced = {};
    final Map<String, int> seeded = {};
    final List<Post> fresh = [];
    int walked = 0;
    for (int page = 1; page <= maxWalkPages; page++) {
      final List<Post> pagePosts = await posts.furAffinityHomeFeed(page: page);
      walked = page;
      if (pagePosts.isEmpty) break;
      final List<Post> deduped = PostClient.dedupeFaPosts(seen, pagePosts);
      bool anyNew = false;
      for (final Post post in deduped) {
        final String author = post.uploaderName ?? '';
        if (author.isEmpty) continue;
        final int cursor = cursors[author] ?? 0;
        final int previousMax = advanced[author] ?? cursor;
        if (post.id > previousMax) advanced[author] = post.id;
        if (cursor == 0) {
          // First scan: only the newest few items of this author
          // (pages arrive newest first, so the first ones taken
          // are the newest).
          final int count = seeded[author] ?? 0;
          if (count < seedPerAuthor) {
            seeded[author] = count + 1;
            fresh.add(post);
            anyNew = true;
          }
        } else if (post.id > cursor) {
          fresh.add(post);
          anyNew = true;
        }
      }
      // A page with nothing new ends the walk: everything below
      // it is older than the cursors.
      if (!anyNew) break;
    }
    _lastWalkPage = walked;
    _pageSeenIds.addAll(seen);
    if (advanced.isNotEmpty) await repository.setCursors(advanced);
    fresh.sort((a, b) => b.id.compareTo(a.id));
    final List<FeedItem> items = fresh.map(furAffinityPostToFeedItem).toList();
    // §329 recent journals from watched artists ride the same
    // FurAffinity feed as Cards (message center, HAR
    // 2026-12-14). A journals failure never sinks the
    // submissions refresh; the list is the recent/unread set,
    // returned whole each refresh like other feeds' items.
    try {
      final List<FurAffinityJournal> journals = await posts
          .furAffinityRecentJournals();
      items.addAll(journals.map(furAffinityJournalToFeedItem));
    } on Object {
      // Submissions already loaded; journals retry next refresh.
    }
    items.sort(
      (a, b) => (b.published ?? DateTime.fromMillisecondsSinceEpoch(0))
          .compareTo(a.published ?? DateTime.fromMillisecondsSinceEpoch(0)),
    );
    return items;
  }

  /// One page of the feed: page 1 is [refresh] (new items only);
  /// further pages walk the home pager onward, one home-feed page
  /// per feed page, deduped and newest first by id. A page past
  /// the end of the home feed is empty.
  Future<List<FeedItem>> fetchPage(int page) async {
    if (page <= 1) return refresh();
    if (_lastWalkPage == 0) await refresh();
    final int homePage = _lastWalkPage + 1;
    final List<Post> pagePosts = await posts.furAffinityHomeFeed(
      page: homePage,
    );
    _lastWalkPage = homePage;
    if (pagePosts.isEmpty) return const [];
    final List<Post> deduped = PostClient.dedupeFaPosts(
      _pageSeenIds,
      pagePosts,
    );
    deduped.sort((a, b) => b.id.compareTo(a.id));
    return deduped.map(furAffinityPostToFeedItem).toList();
  }
}

/// The first signed-in FurAffinity identity (a username plus the
/// `a` + `b` website session cookies), or null when the user has
/// no such account. The same lookup the tag sync uses for the
/// session cookies (`furAffinitySessionCookie`); null when the
/// tree has no `IdentityClient` (tests) instead of throwing.
Future<Identity?> furAffinityFeedIdentity(BuildContext context) async {
  try {
    final List<Identity> identities = await context
        .read<IdentityClient>()
        .all();
    for (final Identity identity in identities) {
      if (!isFurAffinityHost(identity.host)) continue;
      if (identity.username == null) continue;
      if (!hasFurAffinitySession(identity.headers)) continue;
      return identity;
    }
  } on Object catch (_) {
    return null;
  }
  return null;
}

/// Whether the FurAffinity feed can load: a signed-in FurAffinity
/// identity exists. The availability probe outranks the stored
/// headers when FurAffinity is the active identity: a session the
/// site already refused (`AccountClient.furAffinityAvailable` ==
/// false) is not signed in, even though the cookies are still
/// stored.
Future<bool> furAffinityFeedSignedIn(BuildContext context) async {
  // The active client is read before the await: it is the same
  // client after it (the identity lookup does not rebuild it).
  Client? client;
  try {
    client = context.read<Client>();
  } on Object catch (_) {
    client = null;
  }
  final Identity? identity = await furAffinityFeedIdentity(context);
  if (identity == null) return false;
  if (client != null &&
      isFurAffinityHost(client.identity.host) &&
      client.accounts.furAffinityAvailable.value == false) {
    return false;
  }
  return true;
}

/// The feed source for the signed-in FurAffinity identity, or
/// null when there is none. The active client's posts are reused
/// when FurAffinity is the active identity (live traits, live
/// Dio, WebView fallback); otherwise a throwaway [PostClient] is
/// built for the FurAffinity identity with its stored session —
/// the same [createDefaultDio] the app's own [Client] uses —
/// and the source owns its Dio ([FurAffinityFeedSource.dispose]
/// closes it). [PostClient] never reads traits, so the throwaway
/// carries default ones.
Future<FurAffinityFeedSource?> furAffinityFeedSource(
  BuildContext context,
) async {
  // Storage and the active client are read before the await: the
  // identity lookup does not change them.
  final AppStorage storage;
  try {
    storage = context.read<AppStorage>();
  } on Object catch (_) {
    return null;
  }
  Client? client;
  try {
    client = context.read<Client>();
  } on Object catch (_) {
    client = null;
  }
  final Identity? identity = await furAffinityFeedIdentity(context);
  if (identity == null) return null;
  return _furAffinityFeedSourceFor(storage, client, identity);
}

/// [furAffinityFeedSource] for an already-found identity.
Future<FurAffinityFeedSource> furAffinityFeedSourceForIdentity(
  BuildContext context,
  Identity identity,
) async {
  final AppStorage storage = context.read<AppStorage>();
  Client? client;
  try {
    client = context.read<Client>();
  } on Object catch (_) {
    client = null;
  }
  return _furAffinityFeedSourceFor(storage, client, identity);
}

/// Builds the source for [identity]: the active client's posts
/// when FurAffinity is the active identity, else a throwaway
/// [PostClient] bound to the identity (see [furAffinityFeedSource]).
FurAffinityFeedSource _furAffinityFeedSourceFor(
  AppStorage storage,
  Client? client,
  Identity identity,
) {
  final FurAffinityFeedRepository repository = FurAffinityFeedRepository(
    database: storage.sqlite,
  );
  if (client != null && client.identity.id == identity.id) {
    return FurAffinityFeedSource(posts: client.posts, repository: repository);
  }
  final Dio dio = createDefaultDio(identity, queryCache: storage.queryCache);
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
  );
  return FurAffinityFeedSource(
    posts: posts,
    repository: repository,
    ownedDio: dio,
  );
}

/// Opens the FurAffinity sign-in flow: when the FurAffinity
/// identity is the active one, the Resolve entry point itself
/// ([hostSessionCapturePage] — the WebView where the user signs
/// in on furaffinity.net, the same page the "Host unavailable"
/// Resolve flow opens); otherwise the account switcher
/// ([IdentitiesPage]), where the user switches to — or adds —
/// their FurAffinity account and signs in from its Edit page
/// (the capture page always saves into the ACTIVE identity, so
/// opening it while another source is active would save the
/// session onto the wrong account).
Future<void> openFurAffinitySignIn(BuildContext context) async {
  // The active identity is read before the await: the lookup
  // does not switch accounts.
  Identity? active;
  try {
    active = context.read<IdentityClient>().identity;
  } on Object catch (_) {
    active = null;
  }
  final Identity? identity = await furAffinityFeedIdentity(context);
  if (!context.mounted) return;
  final Widget page;
  if (identity != null && active != null && active.id == identity.id) {
    page = hostSessionCapturePage(context, identity);
  } else {
    page = const IdentitiesPage();
  }
  await Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (context) => page));
}
