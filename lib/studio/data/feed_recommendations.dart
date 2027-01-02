import 'package:e1547/shared/data/reddit.dart';
import 'package:e1547/studio/data/feed.dart';
import 'package:e1547/studio/data/feed_client.dart';
import 'package:e1547/studio/data/furaffinity_feed.dart';
import 'package:e1547/studio/data/newgrounds_feed.dart';
import 'package:e1547/studio/data/picarto_feed.dart';
import 'package:e1547/studio/data/ponyvillefm_feed.dart';
import 'package:e1547/studio/data/telegram_feed.dart';

/// A feed the app recommends in the add-feed dialog: one tap
/// subscribes with the preset category, no URL to type. All
/// were verified live (2026-12-05, Global Furry Television
/// (Dogpatch Press, added 2026-12-08, was removed
/// 2026-12-11 after HTTP 403 on device); see
/// `hidden_files/feed-recommendations-blacklist.md`); a `note`
/// carries the recency or format caveat the card shows under
/// the description, so Okami sees it before subscribing.
/// Topic a feed recommendation belongs to in the add-feed
/// dialog (Okami 2026-12-12): the same categories as
/// Accounts/Add source, in display order.
enum FeedTopic {
  furry('Furry'),
  brony('Brony'),
  commissionsShop('Commissions / Shop'),
  characters('Characters'),
  general('General');

  const FeedTopic(this.label);
  final String label;
}

class FeedRecommendation {
  const FeedRecommendation({
    required this.name,
    required this.url,
    required this.category,
    required this.description,
    this.note,
    this.topic = FeedTopic.general,
    this.nsfw = false,
    this.iconUrl,
  });

  /// Display name on the card.
  final String name;

  /// The feed URL to subscribe to.
  final String url;

  /// The category the subscription gets.
  final FeedCategory category;

  /// One-line description on the card.
  final String description;

  /// Recency or format caveat, shown under the description
  /// when present (e.g. "Text-only items — no images").
  final String? note;

  /// Topic section in the add-feed dialog.
  final FeedTopic topic;

  /// §307: adult source — selecting the card presets the
  /// NSFW mark and subscribing always keeps it, so the
  /// feed hides with NSFW off like any NSFW feed.
  final bool nsfw;

  /// §1427: the site's own icon when the feed URL lives on
  /// another host (The Furrest's RSS is its Bluesky account),
  /// so the card and the subscription show the site, not the
  /// feed host. Null keeps the category icon / host favicon.
  final String? iconUrl;
}

/// The FurAffinity feed: not a URL feed — the virtual
/// `furaffinity://feed` subscription, read in-app from the
/// watched-submissions home feed (see `FurAffinityFeedSource`).
/// It is listed first in the Recommended section, but subscribing
/// needs a signed-in FurAffinity account: the dialog checks that
/// first and opens the sign-in flow instead when there is none
/// (the card's note then reads "Sign in to FurAffinity first").
const FeedRecommendation furAffinityFeedRecommendation = FeedRecommendation(
  name: 'FurAffinity',
  url: furAffinityFeedUrl,
  category: FeedCategory.general,
  description:
      'Submissions and/or journals from the artists you watch '
      'on FurAffinity — choose the content below.',
  note: 'Read in the app, newest first — no RSS.',
);

/// The recommended fixed feeds, in card order.
const List<FeedRecommendation> recommendedFeeds = [
  // §669: Picarto live streams in Feeds (official API,
  // guest or signed-in Manage multimedia account).
  FeedRecommendation(
    name: 'Picarto',
    topic: FeedTopic.furry,
    url: picartoFeedUrl,
    category: FeedCategory.videos,
    description: 'Live Picarto streams, newest live channels first.',
    note:
        'No RSS — read in the app from the official Picarto API. '
        'Guest works; sign in under Manage multimedia accounts '
        'to read as your account. Following-only list pending.',
  ),
  FeedRecommendation(
    name: 'Furry Refuge',
    topic: FeedTopic.furry,
    url: 'https://kill-the-newsletter.com/feeds/3j2ds69kgk1j5q55omb4.xml',
    category: FeedCategory.news,
    description: 'Furry news newsletter, daily.',
  ),
  FeedRecommendation(
    name: 'Equestria Daily',
    topic: FeedTopic.brony,
    url: 'https://www.equestriadaily.com/feeds/posts/default',
    category: FeedCategory.news,
    description: 'MLP news, art and community posts.',
  ),
  FeedRecommendation(
    name: 'PonyLatino',
    topic: FeedTopic.brony,
    url: 'https://www.ponylatino.com/feeds/posts/default',
    category: FeedCategory.news,
    description: 'Noticias MLP en español.',
  ),
  FeedRecommendation(
    name: 'Furry Times',
    topic: FeedTopic.furry,
    url: 'https://furrytimes.net/feed/',
    category: FeedCategory.news,
    description: 'Furry news and con coverage.',
  ),
  FeedRecommendation(
    name: 'InFurNation',
    topic: FeedTopic.furry,
    url: 'https://www.infurnation.com/feed/',
    category: FeedCategory.news,
    description: 'Furry news and the Good Furry Awards.',
  ),
  FeedRecommendation(
    name: 'Global Furry Television',
    topic: FeedTopic.furry,
    url: 'https://globalfurrytv.news.blog/feed/',
    category: FeedCategory.news,
    description: 'International furry news and community stories.',
    note: 'WordPress RSS; last post Aug 2026.',
  ),
  FeedRecommendation(
    name: 'Flayrah',
    topic: FeedTopic.furry,
    url: 'https://www.flayrah.com/rss.xml',
    category: FeedCategory.news,
    description: 'Furry news and culture, very active.',
  ),
  // §1427 (Okami 2027-01-01): The Furrest (furrest.net) —
  // furry music events (DJ sets, shows, song releases, tours)
  // and the furry artist index. The site publishes no RSS, so
  // the preset subscribes to the official Bluesky account's
  // public profile RSS (@furrest.net, where its event/index
  // updates post); the icon stays furrest.net's own.
  FeedRecommendation(
    name: 'The Furrest',
    topic: FeedTopic.furry,
    url: 'https://bsky.app/profile/furrest.net/rss',
    category: FeedCategory.music,
    description:
        'Furry music events and artist index updates '
        'from furrest.net.',
    note:
        'The site publishes no RSS — official Bluesky '
        'posts (@furrest.net) via RSS.',
    iconUrl: 'https://furrest.net/favicon.ico',
  ),
  FeedRecommendation(
    name: 'Canterlot Comics',
    topic: FeedTopic.brony,
    url: 'https://www.canterlotcomics.com/news/rss',
    category: FeedCategory.news,
    description: 'Weekly comics news roundup.',
    note: 'Text items; the cover comes from the comic page in the article.',
  ),
  FeedRecommendation(
    name: 'Equestria Gaming',
    topic: FeedTopic.brony,
    url: 'https://www.equestriagaming.net/feeds/posts/default',
    category: FeedCategory.games,
    description: 'Pony games news.',
    note: 'Last post 12 Nov 2026 — may be slowing down.',
  ),
  FeedRecommendation(
    name: 'Furry Writers\u2019 Guild',
    topic: FeedTopic.furry,
    url: 'https://furrywritersguild.com/feed/',
    category: FeedCategory.community,
    description: 'Furry writing news and open markets.',
    note: 'Monthly newsletter, mostly text.',
  ),
  // §307 (Okami 2026-12-13): adult furry culture blog;
  // WordPress RSS, NSFW-marked from the card.
  FeedRecommendation(
    name: 'FurryKink',
    topic: FeedTopic.furry,
    url: 'https://furrykink.com/feed/',
    category: FeedCategory.community,
    description: 'Adult furry culture, slang and kink guides.',
    note: 'NSFW — adult content.',
    nsfw: true,
  ),
  // §437 (Okami 2026-12-15): the station's own news, in the
  // Brony topic. No RSS — the news list page is read in the
  // app, paginating with ?page=2, ?page=3, … (see
  // ponyvillefm_feed.dart).
  FeedRecommendation(
    name: 'PonyvilleFM News',
    topic: FeedTopic.brony,
    url: ponyvilleFmNewsUrl,
    category: FeedCategory.news,
    description: 'PonyvilleFM station news and announcements.',
    note:
        'No RSS — read in the app from the news page. '
        'Latest post: the 10th anniversary.',
  ),
  FeedRecommendation(
    name: 'Horse Music Herald',
    topic: FeedTopic.brony,
    url: 'https://horsemusicherald.com/feed/',
    category: FeedCategory.music,
    description: 'Pony music videos.',
    note:
        'Last post May 2026 — possibly on hiatus. Items are YouTube embeds; '
        'covers come from the video thumbnail.',
  ),
  // §439 (Okami 2026-12-15): Newgrounds evaluated as a
  // Gallery preset — not viable as one: the official
  // Newgrounds.io API is game medals/scoreboards/sign-in,
  // with no content search, tags, artist uploads,
  // favourites or follows, so a preset would be a fake
  // Gallery. What Newgrounds does publish is RSS, so its
  // five official feeds join Recommended (General topic)
  // and read as real feeds instead. API reference:
  // https://www.newgrounds.io/help/components/ (App,
  // CloudSave, Event, Gateway, Loader, Medal, ScoreBoard
  // only) and https://www.newgrounds.io/help/objects/.
  // §695 (Okami 2026-12-18): the user/social feed
  // (newgrounds.com/social) in Feeds, like SoFurry/
  // FurAffinity — virtual subscription read in-app with
  // the saved Newgrounds website session, personalized
  // by follows. First in the Newgrounds group; the five
  // public RSS feeds below stay guest.
  FeedRecommendation(
    name: newgroundsSocialFeedTitle,
    url: newgroundsSocialFeedUrl,
    category: FeedCategory.general,
    description:
        'Submissions from the creators you follow on '
        'Newgrounds (your social feed).',
    note:
        'Website session required — sign in on your '
        'Newgrounds account first. No RSS, no API key.',
  ),
  FeedRecommendation(
    name: newgroundsFavouritesFeedTitle,
    url: newgroundsFavouritesFeedUrl,
    category: FeedCategory.general,
    description: 'Movies from your favourite Newgrounds artists.',
    note: 'Website session required. No RSS, no API key.',
  ),
  FeedRecommendation(
    name: 'Picarto Shop',
    topic: FeedTopic.commissionsShop,
    url: picartoShopFeedUrl,
    category: FeedCategory.projects,
    description: 'Newest Picarto shop products.',
    note: 'Read in the app; purchases stay on Picarto.',
  ),
  FeedRecommendation(
    name: 'Picarto Commissions',
    topic: FeedTopic.commissionsShop,
    url: picartoCommissionsFeedUrl,
    category: FeedCategory.projects,
    description: 'Newest Picarto commission listings.',
    note: 'Read in the app; agreements stay on Picarto.',
  ),
  FeedRecommendation(
    name: 'Newgrounds Weekly Top 10',
    url: 'https://www.newgrounds.com/feeds/weeklytop10.rss',
    category: FeedCategory.general,
    description: 'The Portal weekly top 10 movies and games.',
  ),
  FeedRecommendation(
    name: 'Newgrounds Site News',
    url: 'https://www.newgrounds.com/feeds/sitenews.rss',
    category: FeedCategory.news,
    description: 'Newgrounds site news and announcements.',
  ),
  FeedRecommendation(
    name: 'Newgrounds Daily Top 5',
    url: 'https://www.newgrounds.com/feeds/dailytop5.rss',
    category: FeedCategory.general,
    description: 'The Portal daily top 5 submissions.',
  ),
  FeedRecommendation(
    name: 'Newgrounds Latest Submissions',
    url: 'https://www.newgrounds.com/feeds/latestsubmissions.rss',
    category: FeedCategory.general,
    description: 'The newest Portal submissions.',
  ),
  FeedRecommendation(
    name: 'Newgrounds Weekly Audio Top 5',
    url: 'https://www.newgrounds.com/feeds/weeklyaudiotop5.rss',
    category: FeedCategory.music,
    description: 'The Audio Portal weekly top 5 tracks.',
  ),
  // §479 (Okami 2026-12-15): itch.io in Feeds. Every
  // browse URL has a hidden .xml RSS variant (itch.io
  // blog: add ".xml" to most URLs); project devlogs use
  // devlog.rss. User/tag/project cards are resolvers
  // below.
  FeedRecommendation(
    name: 'itch.io Newest Games',
    topic: FeedTopic.commissionsShop,
    url: 'https://itch.io/games/newest.xml',
    category: FeedCategory.games,
    description: 'The newest games published on itch.io.',
    note: 'Hidden .xml RSS of the browse page.',
  ),
  FeedRecommendation(
    name: 'itch.io Featured Games',
    topic: FeedTopic.commissionsShop,
    url: 'https://itch.io/games/featured.xml',
    category: FeedCategory.games,
    description: 'Featured games on itch.io.',
    note: 'Hidden .xml RSS of the browse page.',
  ),
  FeedRecommendation(
    name: 'itch.io Newest Tools',
    topic: FeedTopic.commissionsShop,
    url: 'https://itch.io/tools/newest.xml',
    category: FeedCategory.projects,
    description: 'The newest tools published on itch.io.',
    note: 'Hidden .xml RSS of the browse page.',
  ),
  FeedRecommendation(
    name: 'itch.io Newest Comics',
    topic: FeedTopic.commissionsShop,
    url: 'https://itch.io/comics/newest.xml',
    category: FeedCategory.general,
    description: 'The newest comics published on itch.io.',
    note: 'Hidden .xml RSS of the browse page.',
  ),
  // §481 (Okami 2026-12-15): itch.io devlogs in Feeds.
  FeedRecommendation(
    name: 'itch.io Devlogs',
    topic: FeedTopic.commissionsShop,
    url: 'https://itch.io/devlogs.xml',
    category: FeedCategory.projects,
    description: 'The most recent devlog posts across itch.io.',
    note: 'Hidden .xml RSS of the devlogs page.',
  ),
];

/// §1427: the preset icon for a subscribed feed URL, when the
/// recommendation carries one (feed host differs from the
/// site). Null keeps the feed host's favicon.
String? knownFeedIconUrl(String feedUrl) {
  for (final FeedRecommendation recommendation in recommendedFeeds) {
    if (recommendation.url == feedUrl && recommendation.iconUrl != null) {
      return recommendation.iconUrl;
    }
  }
  return null;
}

/// What kind of input a resolver card asks for, and how the
/// answer becomes a feed URL.
enum FeedResolverKind {
  telegram,
  youTube,
  instagram,
  tumblr,
  patreon,
  internetArchive,
  spotify,
  soundCloud,
  reddit,
  pinterest,
  itchUser,
  itchTag,
  itchProject,
  itchDevlogs,
}

/// A recommendation that needs one input before subscribing:
/// tap the card, type a username / blog / creator / show /
/// channel, the app resolves it to a feed URL and subscribes.
/// The feed URL is built from public routes (OpenRSS, native
/// RSS, SoundCloud's native feed) — no account, no key.
class FeedResolverRecommendation {
  const FeedResolverRecommendation({
    required this.kind,
    required this.name,
    required this.category,
    required this.description,
    required this.inputLabel,
    required this.inputHint,
    this.note,
  });

  final FeedResolverKind kind;

  /// Display name on the card.
  final String name;

  /// The category the subscription gets.
  final FeedCategory category;

  /// One-line description on the card.
  final String description;

  /// Label of the input the card opens.
  final String inputLabel;

  /// Placeholder of the input the card opens.
  final String inputHint;

  /// Caveat shown under the description when present (e.g.
  /// "Public posts only").
  final String? note;

  /// Resolves the user's input to a feed URL, or null when it
  /// cannot be turned into one (the dialog shows an error
  /// instead of subscribing). The YouTube and SoundCloud
  /// resolvers read a page to find the ID; the rest build the
  /// URL from the input alone and never touch the network.
  Future<String?> resolve(FeedClient client, String input) {
    switch (kind) {
      case FeedResolverKind.telegram:
        return Future.value(telegramFeedUrlFrom(input));
      case FeedResolverKind.youTube:
        return client.youTubeFeedUrl(input);
      case FeedResolverKind.instagram:
        return Future.value(instagramFeedUrl(input));
      case FeedResolverKind.tumblr:
        return Future.value(tumblrFeedUrl(input));
      case FeedResolverKind.patreon:
        return Future.value(patreonFeedUrl(input));
      case FeedResolverKind.internetArchive:
        return Future.value(internetArchiveFeedUrl(input));
      case FeedResolverKind.spotify:
        return Future.value(spotifyFeedUrl(input));
      case FeedResolverKind.soundCloud:
        return client.resolveSoundCloudFeed(input);
      case FeedResolverKind.reddit:
        return Future.value(redditFeedUrl(input));
      case FeedResolverKind.pinterest:
        return Future.value(pinterestFeedUrl(input));
      case FeedResolverKind.itchUser:
        return Future.value(itchUserFeedUrl(input));
      case FeedResolverKind.itchTag:
        return Future.value(itchTagFeedUrl(input));
      case FeedResolverKind.itchProject:
        return Future.value(itchProjectFeedUrl(input));
      case FeedResolverKind.itchDevlogs:
        return Future.value(itchDevlogsFeedUrl(input));
    }
  }
}

/// The resolver cards, in card order.
///
/// Reddit, Instagram, Patreon and Internet Archive
/// deliberately have no card in this release (Okami
/// 2026-12-11): Reddit's RSS ended and its integration is
/// uninvestigated; Instagram via OpenRSS answers 503,
/// Patreon via OpenRSS 404 and Archive.org errored on
/// device, and Okami chose removing laborious erroring
/// feeds over more fixes. Twitter/X likewise has no preset
/// or card. Dogpatch Press was also removed from the fixed
/// recommendations after HTTP 403 on device. The resolver
/// kinds, URL builders and any existing
/// subscriptions/identities stay — removing a card deletes
/// no user data, and a custom feed URL can still be pasted
/// manually. Kept, verified working on device 2026-12-11:
/// Telegram, YouTube, Spotify (OpenRSS) and SoundCloud
/// (native). Pixiv/FANBOX are not resolver cards; they stay
/// and must work (see pixiv_feed.dart / fanbox).
const List<FeedResolverRecommendation> feedResolverRecommendations = [
  // Telegram is guest-only through the public t.me/s preview.
  // No channel is preloaded: the user adds each one, with the
  // optional NSFW checkbox the dialog shows for this resolver.
  FeedResolverRecommendation(
    kind: FeedResolverKind.telegram,
    name: 'Telegram channel',
    category: FeedCategory.general,
    description:
        'A public channel, read as guest from its t.me/s preview — '
        'no account needed.',
    inputLabel: 'Channel name or t.me link',
    inputHint: '@channelname',
    note: 'Public channels only. Photos are preview-sized; videos play.',
  ),
  FeedResolverRecommendation(
    kind: FeedResolverKind.youTube,
    name: 'YouTube channel',
    category: FeedCategory.videos,
    description:
        'Any channel: paste its URL, @handle, /user/ or /c/ link, or a playlist URL.',
    inputLabel: 'Channel URL, @handle or playlist',
    inputHint: 'https://www.youtube.com/@okamiarata',
  ),
  FeedResolverRecommendation(
    kind: FeedResolverKind.tumblr,
    name: 'Tumblr blog',
    category: FeedCategory.general,
    description: 'A Tumblr blog\u2019s native RSS feed — no bridge needed.',
    inputLabel: 'Blog name or URL',
    inputHint: 'staff',
  ),
  FeedResolverRecommendation(
    kind: FeedResolverKind.spotify,
    name: 'Spotify show',
    category: FeedCategory.music,
    description: 'New episodes of a Spotify podcast, via OpenRSS.',
    inputLabel: 'Show URL or ID',
    inputHint: 'https://open.spotify.com/show/4rOoJ6Egrf8K2IrywzwOMk',
    note:
        'Podcasts only. Episodes carry no audio in the feed — no in-app '
        'playback, episodes open in Spotify.',
  ),
  FeedResolverRecommendation(
    kind: FeedResolverKind.soundCloud,
    name: 'SoundCloud user',
    category: FeedCategory.music,
    description:
        'A creator\u2019s tracks with playable audio, from SoundCloud\u2019s native feed.',
    inputLabel: 'SoundCloud username',
    inputHint: 'eelkekleijn',
  ),
  // Pinterest (§206, Okami 2026-12-13): no preset board and
  // no official recommendation — the user supplies a public
  // board/profile link and it becomes that board's public
  // RSS. Pinterest does not document this RSS, so the card
  // states the limits instead of promising it.
  FeedResolverRecommendation(
    kind: FeedResolverKind.pinterest,
    name: 'Pinterest board / profile',
    category: FeedCategory.general,
    description:
        'A public Pinterest board (collection) or profile, '
        'read through its public RSS feed — no account needed.',
    inputLabel: 'Board or profile link',
    inputHint: 'https://www.pinterest.com/user/board/',
    note:
        'Public boards only. Pinterest does not document this '
        'RSS: latest ~25 pins, small thumbnails, and it may '
        'stop working.',
  ),
  // §479 itch.io by user / tag / project.
  FeedResolverRecommendation(
    kind: FeedResolverKind.itchUser,
    name: 'itch.io user',
    category: FeedCategory.games,
    description:
        'New projects from an itch.io creator, through '
        'the hidden .xml RSS of their profile.',
    inputLabel: 'Username or creator link',
    inputHint: 'creator or https://creator.itch.io',
    note: 'Hidden RSS — if it answers empty, use the project devlog card.',
  ),
  FeedResolverRecommendation(
    kind: FeedResolverKind.itchTag,
    name: 'itch.io tag',
    category: FeedCategory.games,
    description:
        'New itch.io games with a tag, through the '
        'hidden .xml RSS of the tag browse page.',
    inputLabel: 'Tag',
    inputHint: 'furry',
  ),
  FeedResolverRecommendation(
    kind: FeedResolverKind.itchProject,
    name: 'itch.io project devlog',
    category: FeedCategory.games,
    description:
        'Devlog posts of one itch.io project, through '
        'its devlog.rss feed.',
    inputLabel: 'Project link or creator/project',
    inputHint: 'https://creator.itch.io/project',
  ),
  FeedResolverRecommendation(
    kind: FeedResolverKind.itchDevlogs,
    name: 'itch.io devlogs by classification',
    category: FeedCategory.projects,
    description:
        'Recent itch.io devlogs of one classification '
        '(games, tools, comics, books…), or all of them.',
    inputLabel: 'Classification (empty = all)',
    inputHint: 'games',
    note: 'Hidden .xml RSS of the devlogs page.',
  ),
];

/// §544/§545 (Okami 2026-12-16): the itch.io and
/// Newgrounds feeds live together in one collapsible
/// group each in the add-feed dialog, like SoFurry —
/// never as loose cards scattered across the topic and
/// "More sources" lists. These predicates are the single
/// definition of group membership, so a card can never
/// appear both inside its group and loose outside it.
bool isItchFeedRecommendation(FeedRecommendation recommendation) =>
    Uri.tryParse(recommendation.url)?.host == 'itch.io';

bool isNewgroundsFeedRecommendation(FeedRecommendation recommendation) =>
    isNewgroundsUserFeedUrl(recommendation.url) ||
    (Uri.tryParse(recommendation.url)?.host.endsWith('newgrounds.com') ??
        false);

bool isGroupedFeedRecommendation(FeedRecommendation recommendation) =>
    isItchFeedRecommendation(recommendation) ||
    isNewgroundsFeedRecommendation(recommendation);

bool isItchFeedResolver(FeedResolverRecommendation resolver) => const {
  FeedResolverKind.itchUser,
  FeedResolverKind.itchTag,
  FeedResolverKind.itchProject,
  FeedResolverKind.itchDevlogs,
}.contains(resolver.kind);

/// A bare name, an `@name`, or a profile URL — the username
/// part, or null when the input carries nothing usable.
String? _usernameFromInput(String input) {
  final String trimmed = input.trim().replaceAll(RegExp(r'^@+'), '');
  if (trimmed.isEmpty) return null;
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri != null && uri.hasScheme && uri.host.isNotEmpty) {
    final List<String> segments = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    if (segments.isEmpty) return null;
    return segments.first;
  }
  final String name = trimmed.split('/').first.trim();
  if (name.isEmpty) return null;
  return name;
}

/// The OpenRSS feed for an Instagram profile: a username,
/// `@username`, or profile URL becomes
/// `openrss.org/feed/www.instagram.com/<user>`. Instagram has
/// no native feeds — this is the only working route (verified
/// 2026-12-05 on `openrss.org/feed/www.instagram.com/nasa`).
String? instagramFeedUrl(String input) {
  final String? username = _usernameFromInput(input);
  if (username == null) return null;
  return 'https://openrss.org/feed/www.instagram.com/$username';
}

/// A Tumblr blog's native RSS feed — no bridge needed (verified
/// 2026-12-05 on `staff.tumblr.com/rss`). A blog name, a
/// `<blog>.tumblr.com` URL or a full `/rss` URL all work; the
/// blog name is the first path segment of a tumblr.com URL, or
/// the bare name before any dot.
String? tumblrFeedUrl(String input) {
  final String trimmed = input.trim();
  if (trimmed.isEmpty) return null;
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri != null && uri.hasScheme && uri.host.isNotEmpty) {
    if (!uri.host.endsWith('tumblr.com')) return null;
    if (uri.path.endsWith('/rss')) return trimmed;
    final String host = uri.host;
    final String blog = host == 'tumblr.com'
        ? uri.pathSegments.firstOrNull ?? ''
        : host.split('.').first;
    if (blog.isEmpty) return null;
    return 'https://$blog.tumblr.com/rss';
  }
  final String blog = trimmed
      .split('/')
      .first
      .split('.')
      .first
      .replaceAll(RegExp(r'^@+'), '')
      .trim();
  if (blog.isEmpty) return null;
  return 'https://$blog.tumblr.com/rss';
}

/// A Patreon creator's public-posts feed, via OpenRSS: prepend
/// `openrss.org/` to the creator page (verified 2026-12-05 on
/// `openrss.org/www.patreon.com/radiowarnerd`). A bare creator
/// name becomes `openrss.org/www.patreon.com/<name>`; a full
/// patreon.com URL (including a `/cw/<creator>/posts` page)
/// keeps its path. Only public posts are reachable — paywalled
/// content is not in the feed.
String? patreonFeedUrl(String input) {
  final String trimmed = input.trim();
  if (trimmed.isEmpty) return null;
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri != null && uri.hasScheme && uri.host.isNotEmpty) {
    if (uri.host != 'www.patreon.com' && uri.host != 'patreon.com') {
      return null;
    }
    final String path = uri.path.replaceAll(RegExp(r'/$'), '');
    if (path.isEmpty) return null;
    return 'https://openrss.org/www.patreon.com$path';
  }
  if (trimmed.contains('/')) return null;
  return 'https://openrss.org/www.patreon.com/$trimmed';
}

/// An Internet Archive member's uploads feed, native:
/// `advancedsearch.php?q=uploader:@member&output=rss` sorted
/// by addeddate desc. The OpenRSS route errored on device
/// (Okami 2026-12-11) and IA serves RSS itself, so no bridge
/// is needed. A `@member` name or a full
/// `archive.org/details/<@member>` URL.
String? internetArchiveFeedUrl(String input) {
  final String trimmed = input.trim();
  if (trimmed.isEmpty) return null;
  String? member;
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri != null && uri.hasScheme && uri.host.isNotEmpty) {
    if (uri.host != 'archive.org' && uri.host != 'www.archive.org') {
      return null;
    }
    final List<String> segments = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    if (segments.length < 2 || segments[0] != 'details') return null;
    member = segments[1];
  } else {
    if (trimmed.contains('/')) return null;
    member = trimmed;
  }
  if (!member.startsWith('@')) member = '@$member';
  final String q = Uri.encodeQueryComponent('uploader:$member');
  return 'https://archive.org/advancedsearch.php?q=$q'
      '&fl%5B%5D=identifier&fl%5B%5D=title'
      '&fl%5B%5D=description&fl%5B%5D=publicdate'
      '&sort%5B%5D=addeddate+desc&rows=50&page=1&output=rss';
}

/// Rewrites a stored OpenRSS Internet Archive subscription to
/// the native IA RSS route; other URLs pass through. Existing
/// data is kept — only the fetch target changes.
String nativeInternetArchiveFeedUrl(String url) {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || uri.host != 'openrss.org') return url;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length >= 3 &&
      segments[0] == 'archive.org' &&
      segments[1] == 'details') {
    return internetArchiveFeedUrl(segments[2]) ?? url;
  }
  return url;
}

/// A Spotify show's new-episodes feed, via OpenRSS — podcasts
/// only (verified 2026-12-05 on The Joe Rogan Experience).
/// A show URL or a bare show ID becomes
/// `openrss.org/feed/open.spotify.com/show/<id>`. The items
/// carry no audio: the feed is a list of new episodes, not a
/// player.
String? spotifyFeedUrl(String input) {
  final String trimmed = input.trim();
  if (trimmed.isEmpty) return null;
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri != null && uri.hasScheme && uri.host.isNotEmpty) {
    if (uri.host == 'openrss.org') return trimmed;
    if (uri.host != 'open.spotify.com') return null;
    final List<String> segments = uri.pathSegments;
    if (segments.length < 2 || segments[0] != 'show') return null;
    return 'https://openrss.org/feed/open.spotify.com/show/${segments[1]}';
  }
  if (trimmed.contains('/')) return null;
  return 'https://openrss.org/feed/open.spotify.com/show/$trimmed';
}

// Sources checked 2026-12-05 and deliberately NOT recommended
// (see hidden_files/feed-recommendations-blacklist.md):
// xxxfurryyiff — feed dead since May 2019 + NSFW;
// FurryFurry.cn and FurryGuides — no RSS at all (wiki /
// events directory, not an article feed); Bandcamp via
// OpenRSS — the feed exists but is empty / still generating
// (recheck runs Sun 6 Dec ~09:25); Reddit via OpenRSS —
// frozen at 12 Nov 2026, fallback only if OpenRSS restores
// Reddit fetching.

/// A public subreddit's former native Atom feed URL, from a
/// bare name, `r/<name>`, or a reddit.com subreddit link (any
/// sort), or null when the input is not a subreddit. Reddit
/// ended `.rss` feeds on 2026-11-13 (see [redditRssEndedHelp]):
/// the URL is still built so the fetch fails with that honest
/// explanation and no broken subscription is stored, and a
/// restored feed would work again. OpenRSS's Reddit route is
/// NOT used: it froze at 2026-11-12.
String? redditFeedUrl(String input) {
  final String trimmed = input.trim();
  if (trimmed.isEmpty) return null;
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri != null && uri.hasScheme && uri.host.isNotEmpty) {
    if (!isRedditHost(uri.host)) return null;
    if (uri.path.toLowerCase().endsWith('.rss')) {
      return 'https://www.reddit.com${uri.path}'
          '${uri.hasQuery ? '?${uri.query}' : ''}';
    }
    final String? name = normalizeRedditSubreddit(trimmed);
    if (name == null) return null;
    return 'https://www.reddit.com/r/$name/new/.rss?limit=25';
  }
  final String? name = normalizeRedditSubreddit(trimmed);
  if (name == null) return null;
  return 'https://www.reddit.com/r/$name/new/.rss?limit=25';
}

/// Whether [input] is a Pinterest link at all (any regional
/// `pinterest.*` host), so Add a feed can answer honestly
/// when the link is a pin/search/section instead of a board
/// or profile.
bool isPinterestLink(String input) {
  final Uri? uri = Uri.tryParse(input.trim());
  if (uri == null || uri.host.isEmpty) return false;
  final String host = uri.host.toLowerCase();
  return host == 'pinterest.com' ||
      host.startsWith('pinterest.') ||
      host.contains('.pinterest.');
}

/// A public Pinterest board's or profile's RSS feed (§206):
/// `<user>/<board>` becomes
/// `https://www.pinterest.com/<user>/<board>.rss` and a bare
/// profile becomes `.../<user>/feed.rss`. Accepts a full
/// board/profile link (any regional Pinterest host, tracking
/// query dropped), a schemeless `pinterest.com/<user>/<board>`
/// link, `user/board`, `@user` or a bare username; an
/// already-`.rss` link is canonicalized to www.pinterest.com.
///
/// Pinterest does not document this RSS (see §205): public
/// boards only, latest ~25 pins, no pagination, and it may
/// stop working — the resolver card says so, and no board is
/// preset or recommended. Pins, search/ideas pages and board
/// sections have no verified RSS and return null.
String? pinterestFeedUrl(String input) {
  String trimmed = input.trim();
  if (trimmed.isEmpty) return null;
  // Schemeless Pinterest link: give it a scheme so it parses
  // as a URL instead of a user/board path.
  final String lower = trimmed.toLowerCase();
  if (lower.startsWith('www.pinterest.') || lower.startsWith('pinterest.')) {
    trimmed = 'https://$trimmed';
  }
  final Uri? uri = Uri.tryParse(trimmed);
  final List<String> segments;
  if (uri != null && uri.hasScheme && uri.host.isNotEmpty) {
    if (!isPinterestLink(trimmed)) return null;
    segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  } else {
    segments = trimmed
        .split('/')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (segments.isNotEmpty) {
      segments[0] = segments[0].replaceAll(RegExp(r'^@+'), '');
    }
  }
  if (segments.isEmpty || segments.length > 2) return null;
  const Set<String> reserved = {
    'pin',
    'search',
    'ideas',
    'today',
    'categories',
    'explore',
    'business',
    'about',
    'login',
    'signup',
    'settings',
    'notifications',
    'messages',
    '_',
  };
  final String user = segments[0];
  if (user.isEmpty || reserved.contains(user.toLowerCase())) return null;
  String encode(String segment) => Uri.encodeComponent(segment);
  if (segments.length == 1) {
    if (user.toLowerCase().endsWith('.rss')) return null;
    return 'https://www.pinterest.com/${encode(user)}/feed.rss';
  }
  String board = segments[1];
  if (board.toLowerCase() == 'feed.rss') {
    return 'https://www.pinterest.com/${encode(user)}/feed.rss';
  }
  if (board.toLowerCase().endsWith('.rss')) {
    board = board.substring(0, board.length - 4);
    if (board.isEmpty) return null;
  }
  if (reserved.contains(board.toLowerCase())) return null;
  return 'https://www.pinterest.com/${encode(user)}/${encode(board)}.rss';
}

/// §479 itch.io user feed: username, creator subdomain
/// link or profile link → profile .xml RSS.
String? itchUserFeedUrl(String input) {
  String trimmed = input.trim().replaceAll(RegExp(r'^@+'), '');
  if (trimmed.isEmpty) return null;
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri != null && uri.hasScheme && uri.host.isNotEmpty) {
    final String host = uri.host.toLowerCase();
    if (host.endsWith('.itch.io')) {
      trimmed = host.substring(0, host.length - '.itch.io'.length);
    } else if (host == 'itch.io') {
      final List<String> segments = uri.pathSegments
          .where((segment) => segment.isNotEmpty)
          .toList();
      if (segments.length < 2 || segments.first != 'profile') return null;
      trimmed = segments[1];
    } else {
      return null;
    }
  } else {
    trimmed = trimmed.split('/').first.split('.').first;
  }
  final String user = trimmed.trim().toLowerCase();
  if (!RegExp(r'^[a-z0-9][a-z0-9_-]*$').hasMatch(user)) return null;
  return 'https://itch.io/profile/$user.xml';
}

/// §479 itch.io tag feed: a tag (optionally
/// `comics/tag` for another classification) → browse
/// .xml RSS.
String? itchTagFeedUrl(String input) {
  String trimmed = input.trim().toLowerCase();
  if (trimmed.startsWith('tag:')) trimmed = trimmed.substring(4).trim();
  if (trimmed.isEmpty) return null;
  String classification = 'games';
  if (trimmed.contains('/')) {
    final List<String> parts = trimmed.split('/');
    if (parts.length != 2) return null;
    classification = parts[0].trim();
    trimmed = parts[1].trim();
  }
  final String slug = trimmed
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  if (slug.isEmpty || !RegExp(r'^[a-z0-9-]+$').hasMatch(classification)) {
    return null;
  }
  return 'https://itch.io/$classification/tag-$slug.xml';
}

/// §479 itch.io project devlog feed: project link,
/// devlog link or `creator/project` → devlog.rss.
String? itchProjectFeedUrl(String input) {
  final String trimmed = input.trim();
  if (trimmed.isEmpty) return null;
  if (trimmed.endsWith('/devlog.rss')) return trimmed;
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri != null && uri.hasScheme && uri.host.isNotEmpty) {
    final String host = uri.host.toLowerCase();
    if (!host.endsWith('.itch.io')) return null;
    final List<String> segments = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    if (segments.isEmpty) return null;
    return 'https://$host/${segments.first}/devlog.rss';
  }
  final List<String> parts = trimmed
      .split('/')
      .where((part) => part.trim().isNotEmpty)
      .toList();
  if (parts.length != 2) return null;
  final String creator = parts[0].trim().toLowerCase();
  final String project = parts[1].trim().toLowerCase();
  if (!RegExp(r'^[a-z0-9][a-z0-9_-]*$').hasMatch(creator) ||
      !RegExp(r'^[a-z0-9][a-z0-9_-]*$').hasMatch(project)) {
    return null;
  }
  return 'https://$creator.itch.io/$project/devlog.rss';
}

/// §481 itch.io devlogs feed: empty/all → every recent
/// devlog; a classification (games, tools, comics,
/// books, physical-games…) → its most-recent devlogs.
String? itchDevlogsFeedUrl(String input) {
  String trimmed = input.trim().toLowerCase();
  if (trimmed.isEmpty || trimmed == 'all' || trimmed == 'devlogs') {
    return 'https://itch.io/devlogs.xml';
  }
  if (trimmed.startsWith('https://itch.io/devlogs')) {
    return trimmed.endsWith('.xml') ? trimmed : '$trimmed.xml';
  }
  trimmed = trimmed
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  if (trimmed.isEmpty) return null;
  return 'https://itch.io/devlogs/most-recent/$trimmed.xml';
}
