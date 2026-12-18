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
/// - §432: refresh returns the whole newest home-feed window
///   plus any new items from deeper windows, like every other
///   feed returns its recent items. Returning new-only made
///   submissions vanish on the next refresh (cursors already
///   advanced) while journals, returned whole, remained —
///   Okami's phone report. Cursors still advance and bound
///   the deeper walk.
/// - A refresh walks past page 1 only while a page contributes
///   a new item, then stops: everything below is older than
///   the cursors.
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

/// §432 what a FurAffinity feed subscription carries, chosen
/// when adding it and editable afterwards. Stored in the
/// virtual URL (`?content=submissions|journals|both`), so no
/// schema change; a legacy bare [furAffinityFeedUrl] reads as
/// [both] — the pre-§432 behaviour, with submissions restored.
enum FurAffinityFeedContent {
  submissions('Submissions'),
  journals('Journals'),
  both('Both');

  const FurAffinityFeedContent(this.label);
  final String label;

  bool get includesSubmissions => this != journals;
  bool get includesJournals => this != submissions;
}

/// The virtual URL for [content].
String furAffinityFeedUrlFor(FurAffinityFeedContent content) =>
    '$furAffinityFeedUrl?content=${content.name}';

/// Whether [url] is a FurAffinity feed subscription (any
/// content choice, including the legacy bare URL).
bool isFurAffinityFeedUrl(String url) =>
    url == furAffinityFeedUrl || url.startsWith('$furAffinityFeedUrl?');

/// The content choice stored in [url]; legacy/unknown values
/// read as [FurAffinityFeedContent.both].
FurAffinityFeedContent furAffinityFeedContentFromUrl(String url) {
  final String? name = Uri.tryParse(url)?.queryParameters['content'];
  return FurAffinityFeedContent.values.firstWhere(
    (content) => content.name == name,
    orElse: () => FurAffinityFeedContent.both,
  );
}

/// The title of the FurAffinity feed subscription and of its items.
const String furAffinityFeedTitle = 'FurAffinity';

/// The FurAffinity feed subscription: the virtual URL, the title,
/// category `FeedCategory.general` (the `FeedSubscription`
/// default — a general-interest feed, the category chips list it
/// like any feed).
FeedSubscription furAffinityFeedSubscription({
  FurAffinityFeedContent content = FurAffinityFeedContent.both,
}) => FeedSubscription(
  url: furAffinityFeedUrlFor(content),
  title: furAffinityFeedTitle,
);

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
FeedItem furAffinityPostToFeedItem(Post post, {String? feedUrl}) {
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
    feedUrl: feedUrl ?? furAffinityFeedUrl,
  );
}

/// §670: the partial post a FurAffinity feed card seeds into
/// the detail skeleton, so tapping the card opens the Gallery
/// detail (loading page) at once — title/author/thumb visible —
/// while `/view/<id>/` loads through the signed-in identity,
/// instead of awaiting the full fetch behind a silent card
/// (Okami 2026-12-17: FA submissions in Feeds did not open).
/// Epoch date + no file + size 0 is the partial marker the
/// loading page keys on; the full submission replaces it.
PartialPost furAffinityFeedPartialPost(FeedItem item, int id) {
  final String summary = item.summary?.trim() ?? '';
  final String? author =
      item.authorName ??
      (summary.toLowerCase().startsWith('by ')
          ? summary.substring(3).trim()
          : null);
  final String imagePath = Uri.tryParse(item.imageUrl ?? '')?.path ?? '';
  final String ext = imagePath.contains('.')
      ? imagePath.split('.').last.toLowerCase()
      : 'jpg';
  return PartialPost(
    id: id,
    file: null,
    sample: item.imageUrl,
    preview: item.imageUrl,
    width: 0,
    height: 0,
    ext: ext.isEmpty ? 'jpg' : ext,
    size: 0,
    tags: item.tags,
    uploaderId: 0,
    uploaderName: author == null || author.isEmpty ? null : author,
    createdAt: DateTime.fromMillisecondsSinceEpoch(0),
    score: 0,
    vote: null,
    isDeleted: false,
    rating: item.nsfw ? Rating.e : Rating.s,
    favCount: 0,
    isFavorited: false,
    commentCount: 0,
    pools: const [],
  );
}

/// §329 a recent watched-artist journal as a feed Card: title,
/// exact journal link, author row with avatar, date and NSFW
/// mark from the row rating. Opening follows the feed reader
/// to the exact journal page.
FeedItem furAffinityJournalToFeedItem(
  FurAffinityJournal journal, {
  String? feedUrl,
}) {
  return FeedItem(
    title: journal.title,
    link: 'https://www.furaffinity.net/journal/${journal.id}/',
    summary: 'Journal by ${journal.displayName}',
    published: journal.published,
    tags: const ['journal'],
    nsfw: journal.rating != 's',
    feedTitle: furAffinityFeedTitle,
    feedUrl: feedUrl ?? furAffinityFeedUrl,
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
/// - [refresh] is the Feeds page's load: the recent window for
///   the chosen content, cursors advanced per author.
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

  /// Historical FAFeed seed size; §432 refresh returns the
  /// whole newest window instead (see [refresh]).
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

  /// The recent items for [content], newest first. Submissions:
  /// the whole newest home-feed window every refresh (§432 —
  /// new-only made them vanish once cursors advanced, leaving
  /// only journals) plus new items from deeper windows while
  /// pages keep contributing them; cursors advance to the max
  /// id seen per author. Journals: the recent/unread set whole.
  /// One side failing never sinks the other when both are
  /// chosen; when everything chosen fails, the first error
  /// throws (signed-out stays an honest error, never empty).
  Future<List<FeedItem>> refresh({
    FurAffinityFeedContent content = FurAffinityFeedContent.both,
  }) async {
    final String feedUrl = furAffinityFeedUrlFor(content);
    final List<FeedItem> items = [];
    Object? firstError;
    StackTrace? firstTrace;
    if (content.includesSubmissions) {
      try {
        items.addAll(await _refreshSubmissions(feedUrl));
      } on Object catch (error, trace) {
        firstError = error;
        firstTrace = trace;
      }
    }
    if (content.includesJournals) {
      try {
        final List<FurAffinityJournal> journals = await posts
            .furAffinityRecentJournals();
        items.addAll(
          journals.map(
            (journal) =>
                furAffinityJournalToFeedItem(journal, feedUrl: feedUrl),
          ),
        );
      } on Object catch (error, trace) {
        firstError ??= error;
        firstTrace ??= trace;
      }
    }
    if (items.isEmpty && firstError != null) {
      Error.throwWithStackTrace(firstError, firstTrace!);
    }
    items.sort(
      (a, b) => (b.published ?? DateTime.fromMillisecondsSinceEpoch(0))
          .compareTo(a.published ?? DateTime.fromMillisecondsSinceEpoch(0)),
    );
    return items;
  }

  Future<List<FeedItem>> _refreshSubmissions(String feedUrl) async {
    final Map<String, int> cursors = await repository.cursors();
    final Set<int> seen = {};
    final Map<String, int> advanced = {};
    final List<Post> fresh = [];
    int walked = 0;
    for (int page = 1; page <= maxWalkPages; page++) {
      final List<Post> pagePosts = await posts.furAffinityHomeFeed(page: page);
      walked = page;
      if (pagePosts.isEmpty) break;
      final List<Post> deduped = PostClient.dedupeFaPosts(seen, pagePosts);
      if (deduped.isEmpty) break;
      bool anyNew = false;
      for (final Post post in deduped) {
        final String author = post.uploaderName ?? '';
        if (author.isEmpty) continue;
        final int cursor = cursors[author] ?? 0;
        final int previousMax = advanced[author] ?? cursor;
        if (post.id > previousMax) advanced[author] = post.id;
        // §432 page 1 is the recent window and always shows;
        // deeper pages contribute only ids above the cursor.
        if (page == 1 || post.id > cursor) fresh.add(post);
        if (post.id > cursor) anyNew = true;
      }
      if (!anyNew) break;
    }
    _lastWalkPage = walked;
    _pageSeenIds.addAll(seen);
    if (advanced.isNotEmpty) await repository.setCursors(advanced);
    fresh.sort((a, b) => b.id.compareTo(a.id));
    return fresh
        .map((post) => furAffinityPostToFeedItem(post, feedUrl: feedUrl))
        .toList();
  }

  /// One page of the feed: page 1 is [refresh]; further pages
  /// walk the home pager onward (submissions only — journals
  /// are one recent set), deduped and newest first by id.
  Future<List<FeedItem>> fetchPage(
    int page, {
    FurAffinityFeedContent content = FurAffinityFeedContent.both,
  }) async {
    if (page <= 1) return refresh(content: content);
    if (!content.includesSubmissions) return const [];
    if (_lastWalkPage == 0) await refresh(content: content);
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
    final String feedUrl = furAffinityFeedUrlFor(content);
    return deduped
        .map((post) => furAffinityPostToFeedItem(post, feedUrl: feedUrl))
        .toList();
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
