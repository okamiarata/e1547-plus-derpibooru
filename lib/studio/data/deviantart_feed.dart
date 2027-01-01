import 'package:dio/dio.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/feed.dart';

/// The DeviantArt followed-entries feed (HAR 2026-12-10):
/// journals and status updates from followed deviants
/// (`/watch/posts` on the website), as a virtual Feeds
/// subscription read through the official OAuth API
/// (`browse/posts/deviantsyouwatch`) with the saved Gallery
/// session. The website's session/CSRF route is never used,
/// and no cookie or token leaves the API client.
///
/// The same entries are the Reading side of Gallery Hot
/// (`order:rank type:reading`); this subscription is their
/// Cards surface in Feeds.
const String deviantArtEntriesFeedUrl = 'deviantart://entries';

/// The title of the entries subscription and of its items.
const String deviantArtEntriesFeedTitle = 'DeviantArt entries';

/// The entries subscription: virtual URL, title, general
/// category (the `FeedSubscription` default).
FeedSubscription deviantArtEntriesFeedSubscription() => FeedSubscription(
  url: deviantArtEntriesFeedUrl,
  title: deviantArtEntriesFeedTitle,
);

String _plain(String? html) => wellFormedUtf16(
  (html ?? '')
      .replaceAll(RegExp(r'<[^>]*>'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim(),
);

/// One normalized entry (see `deviantArtEntryDeviation`) as a
/// feed item, or `null` when it carries no exact link. The
/// card cover is the author's avatar; the summary names the
/// author and carries the excerpt when there is one.
FeedItem? deviantArtEntryFeedItem(Map<String, dynamic> entry) {
  final String link = entry['url']?.toString().trim() ?? '';
  if (link.isEmpty) return null;
  final Map<String, dynamic> author =
      entry['author'] as Map<String, dynamic>? ?? const {};
  final String username = wellFormedUtf16(
    author['username']?.toString().trim() ?? '',
  );
  final String title = _plain(entry['title']?.toString());
  final String excerpt = _plain(
    entry['excerpt']?.toString() ?? entry['body']?.toString(),
  );
  final Object? publishedRaw = entry['published_time'];
  final DateTime? published = publishedRaw is num
      ? DateTime.fromMillisecondsSinceEpoch(
          publishedRaw.toInt() * 1000,
          isUtc: true,
        )
      : DateTime.tryParse(publishedRaw?.toString() ?? '');
  return FeedItem(
    title: title.isEmpty
        ? (excerpt.isEmpty ? 'DeviantArt entry' : excerpt)
        : title,
    link: link,
    summary: [
      if (username.isNotEmpty) 'by $username',
      if (excerpt.isNotEmpty && excerpt != title) excerpt,
    ].join(' — '),
    imageUrl: author['usericon']?.toString(),
    published: published,
    feedTitle: deviantArtEntriesFeedTitle,
    feedUrl: deviantArtEntriesFeedUrl,
  );
}

/// The newest followed entries as feed items, through the
/// official API with the saved session in [headers]. Throws
/// [DeviantArtSessionExpiredException] signed out — the Feeds
/// page shows that as the feed's error card, never a silent
/// empty feed.
Future<List<FeedItem>> fetchDeviantArtEntriesFeed({
  required Map<String, String>? headers,
  Dio? dio,
  int limit = 24,
}) async {
  if (!hasDeviantArtSession(headers)) {
    throw const DeviantArtSessionExpiredException(
      'DeviantArt entries use your followed-deviants feed '
      'and need sign-in. $deviantArtSignInHelp',
    );
  }
  final bool ownDio = dio == null;
  final Dio client = dio ?? Dio();
  try {
    final DeviantArtApiClient api = DeviantArtApiClient(
      dio: client,
      store: DeviantArtSessionStore(headers: headers),
    );
    final page = await api.postsDeviantsYouWatch(offset: 0, limit: limit);
    return [
      for (final Map<String, dynamic> entry in page.results)
        ?deviantArtEntryFeedItem(entry),
    ];
  } finally {
    if (ownDio) client.close();
  }
}

/// Watch categories (HAR 2026-12-10): Deviations and Group
/// deviations from followed deviants/groups, plus Watch All
/// (deviations + entries merged). All are virtual Feeds
/// subscriptions read through the official OAuth API with the
/// saved Gallery session; the website's session/CSRF
/// message-centre route is never used. Group deviations have
/// no official endpoint: they are group-author deviations
/// filtered from the followed feed, so the card list can be
/// sparse or empty when that feed carries none.
const String deviantArtDeviationsFeedUrl = 'deviantart://deviations';
const String deviantArtDeviationsFeedTitle = 'DeviantArt deviations';
const String deviantArtGroupDeviationsFeedUrl = 'deviantart://group-deviations';
const String deviantArtGroupDeviationsFeedTitle = 'DeviantArt group deviations';
const String deviantArtWatchAllFeedUrl = 'deviantart://watch-all';
const String deviantArtWatchAllFeedTitle = 'DeviantArt Watch';

/// Watch Shop (HAR 2026-12-10): defaults to subscription
/// tiers from followed deviants. No official endpoint of
/// its own; tiers ride the followed-entries API and are
/// filtered from it, bounded like group deviations. The
/// website's session/CSRF route is never used, so the card
/// list can be sparse when recent entries carry no tiers.
const String deviantArtShopFeedUrl = 'deviantart://shop';
const String deviantArtShopFeedTitle = 'DeviantArt shop';

/// Watch grouped by artist (HAR 2026-12-10): the website
/// stacks deviations (`stacked=true`) and saves that as an
/// account setting, so its link is the plain Watch link.
/// FluffyHoofs groups the official followed feed locally
/// instead — no account setting is written and the
/// website's session/CSRF route is never used. Stack counts
/// cover only the scanned window (bounded like group
/// deviations), not the website's full stacks.
const String deviantArtGroupedArtistFeedUrl = 'deviantart://grouped-artist';
const String deviantArtGroupedArtistFeedTitle =
    'DeviantArt deviations by artist';

/// Watch Entries submenu (HAR 2026-12-10): Journals and
/// Status updates as their own Feeds subscriptions, filtered
/// from the official followed-entries API over a bounded
/// scan, like Shop tiers.
const String deviantArtJournalsFeedUrl = 'deviantart://journals';
const String deviantArtJournalsFeedTitle = 'DeviantArt journals';
const String deviantArtStatusFeedUrl = 'deviantart://status';
const String deviantArtStatusFeedTitle = 'DeviantArt status updates';

/// Watch Shop Exclusives (HAR 2026-12-10): deviations
/// offered for sale from followed deviants, filtered by
/// their sale marks from the official followed feed over
/// a bounded scan, like group deviations. The website's
/// session/CSRF route is never used, so the card list can
/// be sparse when the official feed carries no sale marks.
const String deviantArtExclusivesFeedUrl = 'deviantart://exclusives';
const String deviantArtExclusivesFeedTitle = 'DeviantArt exclusives';

/// Watch Shop Originals (HAR 2026-12-10): deviations whose
/// original is offered for sale, filtered by their
/// `originals` block from the official followed feed over
/// a bounded scan, like Exclusives.
const String deviantArtOriginalsFeedUrl = 'deviantart://originals';
const String deviantArtOriginalsFeedTitle = 'DeviantArt originals';

/// Watch Shop Crafts/Merch (HAR 2026-12-10): deviations
/// offered for sale, filtered by their sale marks from
/// the official followed feed over a bounded scan, like
/// Exclusives/Originals.
const String deviantArtCraftsFeedUrl = 'deviantart://crafts';
const String deviantArtCraftsFeedTitle = 'DeviantArt crafts';
const String deviantArtMerchFeedUrl = 'deviantart://merch';
const String deviantArtMerchFeedTitle = 'DeviantArt merch';

/// Watch Shop Premium Downloads (HAR 2026-12-10):
/// deviations sold as premium downloads (`pcp` sale block,
/// `onSaleAs: [pcp]`), filtered from the official followed
/// feed over a bounded scan, like the other Shop submenus.
const String deviantArtPremiumDownloadsFeedUrl =
    'deviantart://premium-downloads';
const String deviantArtPremiumDownloadsFeedTitle =
    'DeviantArt premium downloads';

/// Whether [url] is one of the virtual DeviantArt Watch
/// subscriptions (entries, deviations, group deviations, All).
bool isDeviantArtWatchFeedUrl(String url) => const {
  deviantArtEntriesFeedUrl,
  deviantArtDeviationsFeedUrl,
  deviantArtGroupDeviationsFeedUrl,
  deviantArtWatchAllFeedUrl,
  deviantArtShopFeedUrl,
  deviantArtGroupedArtistFeedUrl,
  deviantArtJournalsFeedUrl,
  deviantArtStatusFeedUrl,
  deviantArtExclusivesFeedUrl,
  deviantArtOriginalsFeedUrl,
  deviantArtCraftsFeedUrl,
  deviantArtMerchFeedUrl,
  deviantArtPremiumDownloadsFeedUrl,
}.contains(url);

/// One official-API deviation as a Feeds card, or `null`
/// without an exact link. Cover is the preview/thumb, else
/// the author's avatar; AI/mature facts ride as tags/nsfw.
FeedItem? deviantArtDeviationFeedItem(
  Map<String, dynamic> deviation, {
  required String feedUrl,
  required String feedTitle,
}) {
  final String link = deviation['url']?.toString().trim() ?? '';
  if (link.isEmpty) return null;
  final Map<String, dynamic> author =
      deviation['author'] as Map<String, dynamic>? ?? const {};
  final String username = wellFormedUtf16(
    author['username']?.toString().trim() ?? '',
  );
  String? image;
  for (final String key in const ['preview', 'content']) {
    final Object? nested = deviation[key];
    if (nested is Map && nested['src']?.toString().isNotEmpty == true) {
      image = nested['src'].toString();
      break;
    }
  }
  if (image == null && deviation['thumbs'] is List) {
    int best = -1;
    for (final Object? thumb in deviation['thumbs'] as List) {
      if (thumb is! Map) continue;
      final int width = thumb['width'] is num
          ? (thumb['width'] as num).toInt()
          : 0;
      final String? src = thumb['src']?.toString();
      if (src != null && src.isNotEmpty && width >= best) {
        best = width;
        image = src;
      }
    }
  }
  image ??= author['usericon']?.toString();
  final Object? publishedRaw = deviation['published_time'];
  final DateTime? published = publishedRaw is num
      ? DateTime.fromMillisecondsSinceEpoch(
          publishedRaw.toInt() * 1000,
          isUtc: true,
        )
      : DateTime.tryParse(
          deviation['publishedTime']?.toString() ??
              publishedRaw?.toString() ??
              '',
        );
  final String title = _plain(deviation['title']?.toString());
  final String excerpt = _plain(deviation['excerpt']?.toString());
  return FeedItem(
    title: title.isEmpty ? 'DeviantArt deviation' : title,
    link: link,
    summary: [
      if (username.isNotEmpty) 'by $username',
      if (excerpt.isNotEmpty && excerpt != title) excerpt,
    ].join(' — '),
    imageUrl: image,
    published: published,
    tags: [
      if (deviation['is_ai_generated'] == true ||
          deviation['isAiGenerated'] == true)
        'ai_generated',
    ],
    nsfw: deviation['is_mature'] == true || deviation['isMature'] == true,
    feedTitle: feedTitle,
    feedUrl: feedUrl,
  );
}

/// A Watch subscription's newest items through the official
/// API. Throws [DeviantArtSessionExpiredException] signed
/// out, like the entries feed.
Future<List<FeedItem>> fetchDeviantArtWatchFeed(
  String feedUrl, {
  required Map<String, String>? headers,
  Dio? dio,
  int limit = 24,
}) async {
  if (!hasDeviantArtSession(headers)) {
    throw const DeviantArtSessionExpiredException(
      'DeviantArt Watch uses your followed-deviants feed '
      'and needs sign-in. $deviantArtSignInHelp',
    );
  }
  final bool ownDio = dio == null;
  final Dio client = dio ?? Dio();
  try {
    final DeviantArtApiClient api = DeviantArtApiClient(
      dio: client,
      store: DeviantArtSessionStore(headers: headers),
    );
    if (feedUrl == deviantArtEntriesFeedUrl) {
      final page = await api.postsDeviantsYouWatch(offset: 0, limit: limit);
      return [
        for (final Map<String, dynamic> entry in page.results)
          ?deviantArtEntryFeedItem(entry),
      ];
    }
    if (feedUrl == deviantArtShopFeedUrl ||
        feedUrl == deviantArtJournalsFeedUrl ||
        feedUrl == deviantArtStatusFeedUrl) {
      final ({String title, bool Function(Map<String, dynamic>) keep}) spec =
          switch (feedUrl) {
            deviantArtJournalsFeedUrl => (
              title: deviantArtJournalsFeedTitle,
              keep: deviantArtDeviationIsJournal,
            ),
            deviantArtStatusFeedUrl => (
              title: deviantArtStatusFeedTitle,
              keep: deviantArtDeviationIsStatus,
            ),
            _ => (
              title: deviantArtShopFeedTitle,
              keep: deviantArtDeviationIsTier,
            ),
          };
      final List<Map<String, dynamic>> kept = [];
      int offset = 0;
      while (kept.length < limit && offset < 1000) {
        final page = await api.postsDeviantsYouWatch(offset: offset, limit: 50);
        kept.addAll(page.results.where(spec.keep));
        if (!page.hasMore || page.results.isEmpty) break;
        offset = page.nextOffset ?? offset + page.results.length;
      }
      return [
        for (final Map<String, dynamic> entry in kept.take(limit))
          ?deviantArtDeviationFeedItem(
            entry,
            feedUrl: feedUrl,
            feedTitle: spec.title,
          ),
      ];
    }
    if (feedUrl == deviantArtGroupedArtistFeedUrl) {
      final List<Map<String, dynamic>> scanned = [];
      int offset = 0;
      while (offset < 1000 &&
          deviantArtGroupDeviationsByArtist(scanned).length < limit) {
        final page = await api.deviantsYouWatch(offset: offset, limit: 50);
        scanned.addAll(page.results);
        if (!page.hasMore || page.results.isEmpty) break;
        offset = page.nextOffset ?? offset + page.results.length;
      }
      final List<FeedItem> items = [];
      for (final DeviantArtArtistStack stack
          in deviantArtGroupDeviationsByArtist(scanned).take(limit)) {
        final FeedItem? item = deviantArtDeviationFeedItem(
          stack.deviation,
          feedUrl: deviantArtGroupedArtistFeedUrl,
          feedTitle: deviantArtGroupedArtistFeedTitle,
        );
        if (item == null) continue;
        items.add(
          stack.count > 1
              ? item.copyWith(
                  summary: [
                    ?item.summary,
                    '+${stack.count - 1} more from this artist in the scanned feed',
                  ].join(' — '),
                )
              : item,
        );
      }
      return items;
    }
    final ({
      String title,
      bool Function(Map<String, dynamic>)? keep,
      bool mergeEntries,
    })
    spec = switch (feedUrl) {
      deviantArtGroupDeviationsFeedUrl => (
        title: deviantArtGroupDeviationsFeedTitle,
        keep: deviantArtDeviationIsGroup,
        mergeEntries: false,
      ),
      deviantArtExclusivesFeedUrl => (
        title: deviantArtExclusivesFeedTitle,
        keep: deviantArtDeviationIsExclusive,
        mergeEntries: false,
      ),
      deviantArtOriginalsFeedUrl => (
        title: deviantArtOriginalsFeedTitle,
        keep: deviantArtDeviationIsOriginal,
        mergeEntries: false,
      ),
      deviantArtCraftsFeedUrl => (
        title: deviantArtCraftsFeedTitle,
        keep: deviantArtDeviationIsCraft,
        mergeEntries: false,
      ),
      deviantArtMerchFeedUrl => (
        title: deviantArtMerchFeedTitle,
        keep: deviantArtDeviationIsMerch,
        mergeEntries: false,
      ),
      deviantArtPremiumDownloadsFeedUrl => (
        title: deviantArtPremiumDownloadsFeedTitle,
        keep: deviantArtDeviationIsPremiumDownload,
        mergeEntries: false,
      ),
      deviantArtWatchAllFeedUrl => (
        title: deviantArtWatchAllFeedTitle,
        keep: null,
        mergeEntries: true,
      ),
      _ => (
        title: deviantArtDeviationsFeedTitle,
        keep: null,
        mergeEntries: false,
      ),
    };
    final List<Map<String, dynamic>> deviations = [];
    int offset = 0;
    while (deviations.length < limit && offset < 1000) {
      final page = await api.deviantsYouWatch(
        offset: offset,
        limit: spec.keep != null ? 50 : limit,
      );
      deviations.addAll(
        spec.keep != null ? page.results.where(spec.keep!) : page.results,
      );
      if (spec.keep == null || !page.hasMore || page.results.isEmpty) break;
      offset = page.nextOffset ?? offset + page.results.length;
    }
    final List<FeedItem> items = [
      for (final Map<String, dynamic> deviation in deviations.take(limit))
        ?deviantArtDeviationFeedItem(
          deviation,
          feedUrl: feedUrl,
          feedTitle: spec.title,
        ),
    ];
    if (spec.mergeEntries) {
      final page = await api.postsDeviantsYouWatch(offset: 0, limit: limit);
      // Dedupe by link: when one followed-feed route is
      // retired the other serves both legs, and Watch must
      // not show every item twice.
      final Set<String> seen = {for (final FeedItem item in items) item.link};
      items.addAll([
        for (final Map<String, dynamic> entry in page.results)
          if (deviantArtEntryFeedItem(entry) case final FeedItem item
              when seen.add(item.link))
            item.copyWith(feedTitle: spec.title, feedUrl: feedUrl),
      ]);
      items.sort(
        (a, b) => (b.published ?? DateTime.fromMillisecondsSinceEpoch(0))
            .compareTo(a.published ?? DateTime.fromMillisecondsSinceEpoch(0)),
      );
    }
    return items.take(limit).toList();
  } finally {
    if (ownDio) client.close();
  }
}
