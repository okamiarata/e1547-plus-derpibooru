import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/feed.dart';

/// SoFurry follows feeds (`/feed…`): the server personalizes
/// them by the signed-in account's follows, so each needs a
/// named SoFurry identity with a website session. Cookie only
/// to sofurry.com/www; the PAT/OAuth Bearer is never sent here
/// and never mixed with the cookie. Hot is a different
/// section (`/popular`) and never uses these feeds.
const String soFurryFeedUrl = 'sofurry://feed';
const String soFurryFeedTitle = 'SoFurry feed — Submissions';

/// One addable SoFurry feed source: a `/feed` query variant
/// with its own virtual subscription URL, so `/feed` and
/// `/feed?tab=submissions` stay distinct options even when
/// the server resolves them to the same list.
class SoFurryFeedVariant {
  const SoFurryFeedVariant({
    required this.id,
    required this.title,
    required this.description,
    required this.query,
  });

  final String id;
  final String title;
  final String description;

  /// The `/feed` query parameters for this variant.
  final Map<String, String> query;

  String get url => id == 'submissions' ? soFurryFeedUrl : 'sofurry://feed/$id';

  /// The site URL this variant reads (for display/tests).
  String get siteUrl => Uri.parse(
    '$soFurryBaseUrl/feed',
  ).replace(queryParameters: query.isEmpty ? null : query).toString();
}

const List<SoFurryFeedVariant> soFurryFeedVariants = [
  SoFurryFeedVariant(
    id: 'submissions',
    title: soFurryFeedTitle,
    description: 'Submissions from artists you follow on SoFurry.',
    query: {'tab': 'submissions'},
  ),
  SoFurryFeedVariant(
    id: 'all',
    title: 'SoFurry feed — All',
    description: 'Your SoFurry follows feed, all tabs.',
    query: {},
  ),
  SoFurryFeedVariant(
    id: 'popular',
    title: 'SoFurry feed — Popular submissions',
    description: 'Popular submissions in your SoFurry follows feed.',
    query: {'tab': 'submissions', 'sort': 'popular'},
  ),
  SoFurryFeedVariant(
    id: 'artwork',
    title: 'SoFurry feed — Artwork',
    description: 'Artwork submissions from artists you follow.',
    query: {'tab': 'submissions', 'category': 'artwork'},
  ),
  SoFurryFeedVariant(
    id: 'photography',
    title: 'SoFurry feed — Photography',
    description: 'Photography submissions from artists you follow.',
    query: {'tab': 'submissions', 'category': 'photography'},
  ),
  SoFurryFeedVariant(
    id: 'writing',
    title: 'SoFurry feed — Writing',
    description: 'Writing submissions from artists you follow.',
    query: {'tab': 'submissions', 'category': 'writing'},
  ),
  SoFurryFeedVariant(
    id: 'music',
    title: 'SoFurry feed — Music',
    description: 'Music submissions from artists you follow.',
    query: {'tab': 'submissions', 'category': 'music'},
  ),
  SoFurryFeedVariant(
    id: 'video',
    title: 'SoFurry feed — Video',
    description: 'Video submissions from artists you follow.',
    query: {'tab': 'submissions', 'category': 'video'},
  ),
  SoFurryFeedVariant(
    id: 'threedee',
    title: 'SoFurry feed — 3D',
    description: '3D submissions from artists you follow.',
    query: {'tab': 'submissions', 'category': 'threedee'},
  ),
  SoFurryFeedVariant(
    id: 'games',
    title: 'SoFurry feed — Games',
    description: 'Game submissions from artists you follow.',
    query: {'tab': 'submissions', 'category': 'games'},
  ),
];

/// The variant a virtual subscription URL names, or null.
SoFurryFeedVariant? soFurryFeedVariantForUrl(String url) {
  for (final SoFurryFeedVariant variant in soFurryFeedVariants) {
    if (variant.url == url) return variant;
  }
  return null;
}

String _escapeHtml(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// One SoFurry feed post as a feed item: submission link,
/// author named and linked to `/u/<handle>` in the reader
/// content, cover image for the card and the Gallery viewer.
FeedItem soFurryPostToFeedItem(
  Post post, {
  int servedIndex = 0,
  SoFurryFeedVariant variant = const SoFurryFeedVariant(
    id: 'submissions',
    title: soFurryFeedTitle,
    description: '',
    query: {'tab': 'submissions'},
  ),
}) {
  final String link = post.sources.isNotEmpty
      ? post.sources.first
      : soFurryBaseUrl;
  final String? author = post.uploaderName;
  final String title = post.description.split('\n').first.trim();
  final String? image =
      soFurryImagePreview(post.sample) ?? soFurryImagePreview(post.preview);
  final StringBuffer content = StringBuffer();
  if (image != null && image.isNotEmpty) {
    content.write('<p><img src="${_escapeHtml(image)}" alt=""></p>');
  }
  if (author != null && author.isNotEmpty) {
    content.write(
      '<p>by <a href="${_escapeHtml(soFurryUserUrl(author))}">'
      '${_escapeHtml(author)}</a></p>',
    );
  }
  if (post.description.trim().isNotEmpty) {
    content.write('<p>${_escapeHtml(post.description.trim())}</p>');
  }
  return FeedItem(
    title: title.isEmpty ? 'SoFurry update' : title,
    link: link,
    summary: author == null || author.isEmpty ? null : 'by $author',
    content: content.isEmpty ? null : content.toString(),
    imageUrl: image,
    kind: post.type == PostType.video
        ? FeedItemKind.video
        : post.type == PostType.audio
        ? FeedItemKind.audio
        : FeedItemKind.article,
    published: post.createdAt.millisecondsSinceEpoch == 0
        ? null
        : post.createdAt,
    discoveredAt: DateTime.now().subtract(Duration(seconds: servedIndex)),
    nsfw: post.rating != Rating.s,
    tags: [for (final List<String> v in post.tags.values) ...v],
    feedTitle: variant.title,
    feedUrl: variant.url,
  );
}

/// Parses one follows-feed payload (Remix `.data` JSON or the
/// server-rendered page) into feed items, deduped by link.
List<FeedItem> soFurryFeedItemsFromPayload(
  Object? payload, {
  SoFurryFeedVariant? variant,
}) {
  final parsed = payload is String
      ? soFurryListPageFromHtml(payload)
      : soFurryListPageFromJson(payload);
  final Set<String> seen = {};
  final List<FeedItem> items = [];
  for (final Post post in parsed.posts) {
    if (post.sources.isEmpty || !seen.add(post.sources.first)) continue;
    items.add(
      soFurryPostToFeedItem(
        post,
        servedIndex: items.length,
        variant: variant ?? soFurryFeedVariants.first,
      ),
    );
  }
  return items;
}

/// Fetches one follows-feed variant with the website-session
/// cookie, paging sequentially (real `page=1,2,3…`) until a page
/// repeats, comes back empty, or three pages are read. Throws
/// a readable, actionable [SoFurryException] when the session
/// is missing/expired or no list is served — never a silent
/// empty or broken subscription.
Future<List<FeedItem>> fetchSoFurryFeed({
  required String? cookie,
  SoFurryFeedVariant? variant,
  Dio? dio,
}) async {
  if (cookie == null || cookie.isEmpty) {
    throw const SoFurryException(
      'Sign in on SoFurry first: add your named SoFurry '
      'source/account, connect the website session and save '
      'it manually with the checkmark.',
    );
  }
  final SoFurryFeedVariant feed = variant ?? soFurryFeedVariants.first;
  final Dio client = dio ?? Dio();
  final List<FeedItem> items = [];
  final Set<String> seen = {};
  for (int page = 1; page <= 3; page++) {
    ({List<Post> posts, bool hasNextPage, bool foundList})? parsed;
    Object? lastError;
    for (final String url in [
      '$soFurryBaseUrl/feed.data',
      '$soFurryBaseUrl/feed',
    ]) {
      try {
        final Object? payload = await soFurryJsonGet(
          client,
          url,
          queryParameters: {
            ...feed.query,
            'page': page,
            'per_page': 24,
            'max_rating': soFurryMaxRating(nsfwHidden: nsfwHiddenSwitch.value),
          },
          websiteCookie: cookie,
          // Personalized by follows: the cookie goes first,
          // never a guest read that would show general results.
          preferSession: true,
        );
        final candidate = payload is String
            ? soFurryListPageFromHtml(payload)
            : soFurryListPageFromJson(payload);
        if (candidate.foundList) {
          parsed = candidate;
          break;
        }
      } on SoFurryException catch (error) {
        lastError = error;
        continue;
      }
    }
    if (parsed == null) {
      if (items.isNotEmpty) break;
      throw SoFurryException(
        'SoFurry feed served no readable submissions list. '
        'Reconnect the website session from your named '
        'SoFurry account (save manually with the checkmark) '
        'and try again.${lastError == null ? '' : ' ($lastError)'}',
      );
    }
    int added = 0;
    for (final Post post in parsed.posts) {
      if (post.sources.isEmpty || !seen.add(post.sources.first)) continue;
      items.add(
        soFurryPostToFeedItem(post, servedIndex: items.length, variant: feed),
      );
      added++;
    }
    if (added == 0 || !parsed.hasNextPage) break;
  }
  return items;
}
