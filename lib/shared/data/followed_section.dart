import 'package:e1547/shared/data/anthroart.dart';
import 'package:e1547/shared/data/bluesky.dart';
import 'package:e1547/shared/data/booth.dart';
import 'package:e1547/shared/data/custom_hosts.dart';
import 'package:e1547/shared/data/danbooru.dart';
import 'package:e1547/shared/data/deviantart.dart';
import 'package:e1547/shared/data/ehentai.dart';
import 'package:e1547/shared/data/furaffinity.dart';
import 'package:e1547/shared/data/furpic.dart';
import 'package:e1547/shared/data/fursuitdb.dart';
import 'package:e1547/shared/data/hosts.dart';
import 'package:e1547/shared/data/inkbunny.dart';
import 'package:e1547/shared/data/itaku.dart';
import 'package:e1547/shared/data/itch.dart';
import 'package:e1547/shared/data/json_gallery.dart';
import 'package:e1547/shared/data/komga.dart';
import 'package:e1547/shared/data/mangadex.dart';
import 'package:e1547/shared/data/philomena.dart';
import 'package:e1547/shared/data/pixiv.dart';
import 'package:e1547/shared/data/reddit.dart';
import 'package:e1547/shared/data/rule34.dart';
import 'package:e1547/shared/data/sofurry.dart';
import 'package:e1547/shared/data/tailspace.dart';
import 'package:e1547/shared/data/twitter.dart';
import 'package:e1547/shared/data/weasyl.dart';
import 'package:e1547/shared/data/wilddream.dart';
import 'package:e1547/shared/data/yerf.dart';

/// §324: which Gallery sources get a Followed section.
/// Only sources whose original site has artist/creator
/// profiles with a real follow/watch. Tag-board sources
/// (e621/e926, Derpibooru/Philomena, Danbooru/blep, Rule34)
/// treat artists as tags, not profiles, so they never get
/// Followed — their local equivalent is Subscribe. E-Hentai/
/// ExHentai watched tags are likewise not artist follows.
enum FollowedSectionKind {
  /// Verified listing of followed artists' newest works.
  listing,

  /// Follow exists on the source, but listing/following from
  /// the app still needs a sanitized HAR. Section is present
  /// with an honest pending state, never fake data.
  pendingHar,

  /// No artist follow on the original source.
  none,
}

class FollowedSection {
  const FollowedSection(this.kind, {this.sourceName = '', this.tags});

  final FollowedSectionKind kind;
  final String sourceName;

  /// Search tags that load the listing, when verified.
  final String? tags;

  bool get visible => kind != FollowedSectionKind.none;
}

FollowedSection followedSectionForHost(String host) {
  if (isPixivHost(host)) {
    return const FollowedSection(
      FollowedSectionKind.listing,
      sourceName: 'Pixiv',
      tags: 'pixiv:newest-followed',
    );
  }
  if (isDeviantArtHost(host)) {
    return const FollowedSection(
      FollowedSectionKind.listing,
      sourceName: 'DeviantArt',
      tags: 'deviantart:watch-all',
    );
  }
  if (isBlueskyHost(host)) {
    // Signed-in home timeline; guest sees the honest sign-in
    // state in the builder.
    return const FollowedSection(
      FollowedSectionKind.listing,
      sourceName: 'Bluesky',
      tags: '',
    );
  }
  if (isFurAffinityHost(host)) {
    return const FollowedSection(
      FollowedSectionKind.listing,
      sourceName: 'FurAffinity',
    );
  }
  if (isBoothHost(host)) {
    return const FollowedSection(
      FollowedSectionKind.listing,
      sourceName: 'BOOTH',
      tags: 'following:me',
    );
  }
  // Follow/watch exists on the original site; app listing
  // still needs a sanitized HAR per source.
  if (isSoFurryHost(host)) {
    // §338 HAR: /feed.data?tab=submissions is Post Updates.
    return const FollowedSection(
      FollowedSectionKind.listing,
      sourceName: 'SoFurry',
      tags: 'sofurry:feed',
    );
  }
  if (isWildDreamHost(host)) {
    // §339 HAR: /art/index/activity is Post Updates from
    // watched artists.
    return const FollowedSection(
      FollowedSectionKind.listing,
      sourceName: 'WildDream',
      tags: 'wilddream:activity',
    );
  }
  if (isWeasylHost(host)) {
    // §341: Weasyl has no updates feed; Post Updates
    // aggregates each followed artist's gallery (§341).
    return const FollowedSection(
      FollowedSectionKind.listing,
      sourceName: 'Weasyl',
      tags: 'weasyl:followed',
    );
  }
  if (isInkbunnyHost(host)) {
    // §335 HAR: unread submissions from watched artists on
    // the signed API session.
    return const FollowedSection(
      FollowedSectionKind.listing,
      sourceName: 'Inkbunny',
      tags: 'inkbunny:unread',
    );
  }
  if (isItakuHost(host)) {
    // §333 HAR: by_following=true on galleries/posts.
    return const FollowedSection(
      FollowedSectionKind.listing,
      sourceName: 'Itaku',
      tags: 'itaku:by-following',
    );
  }
  if (isItchHost(host)) {
    // §477: personal games feed from followed creators,
    // read with the website session (no API endpoint).
    return const FollowedSection(
      FollowedSectionKind.listing,
      sourceName: 'itch.io',
      tags: 'itch:feed',
    );
  }
  if (isTailspaceHost(host)) {
    // §336 HAR: personal feed grid (browse-feed) is Post
    // Updates; Tailspace stays a Custom Host, no preset.
    return const FollowedSection(
      FollowedSectionKind.listing,
      sourceName: 'Tailspace',
      tags: 'tailspace:feed',
    );
  }
  if (isNewgroundsHost(host)) {
    // §874 HARs: /social is the following feed (Post
    // Updates), favorite-artists-movies its movies
    // variant; no follows-list capture, so Follows
    // stays unlisted rather than invented.
    return const FollowedSection(
      FollowedSectionKind.listing,
      sourceName: 'Newgrounds',
      tags: 'newgrounds:feed',
    );
  }
  if (isPawchiveHost(host)) {
    // §877 HAR /favorites: favourite creators are the
    // Follows list; Post Updates aggregates their
    // newest posts (`pawchive:feed`).
    return const FollowedSection(
      FollowedSectionKind.listing,
      sourceName: 'Pawchive',
      tags: 'pawchive:feed',
    );
  }
  // §354: a Dev Tools JSON source that declared follows
  // and/or post-updates endpoints gets the sections;
  // without endpoints there is nothing honest to show.
  final JsonGallerySpec? jsonSpec = jsonGallerySpecForHost(host);
  if (jsonSpec != null && (jsonSpec.hasFollows || jsonSpec.hasPostUpdates)) {
    return FollowedSection(
      FollowedSectionKind.listing,
      sourceName: jsonSpec.name,
      tags: jsonSpec.hasPostUpdates ? 'json:post-updates' : '',
    );
  }
  // FANBOX follows live in its Feeds section (Follows/New),
  // other Custom Hosts have no verified artist follow,
  // and tag boards have no artist profiles to follow.
  return const FollowedSection(FollowedSectionKind.none);
}

/// §355: account-section capabilities. A read-only source
/// (no real profile/favourites/follow on the original, or
/// none wired in the app) shows none of Profile /
/// Favourites / Follows / Post Updates / Comic Updates,
/// even if the user typed a username for its website
/// session. Dev Tools JSON sources are the exception the
/// user controls: each section exists only when they
/// explicitly assigned it (profile artist, favourites or
/// like endpoint, follows / post-updates endpoint).
bool sourceHasProfileSection(String host, {Map<String, String>? headers}) {
  final JsonGallerySpec? spec = jsonGallerySpecForHost(host);
  if (spec != null) return spec.profileArtist.isNotEmpty;
  if (isKomgaIdentity(headers)) return false;
  if (isCustomHostGalleryHost(host) && !isEhentaiFamilyHost(host)) {
    return false;
  }
  // §994: nhentai account favourites/profile are not
  // wired; Bookmarks replaces them, no dead section.
  return !isTwitterHost(host) &&
      !isYerfHost(host) &&
      !isAnthroArtHost(host) &&
      !isFursuitDbHost(host) &&
      !isFurPicHost(host) &&
      !isRule34Host(host) &&
      !isNhentaiHost(host) &&
      // §1097: Hanimu manga has no profile/favourite
      // surface in the app; Bookmarks replaces them.
      !isHanimuHost(host) &&
      !isVerComicsPornoHost(host) &&
      !isVerMangaPornoHost(host) &&
      // §1188: Nyiff guest-only, no profile.
      !isNyiffHost(host) &&
      // §1280: LionWebsite guest-only, no profile.
      !isLionWebsiteHost(host) &&
      // §1280: Yiff Party guest-only, no profile.
      !isYiffPartyHost(host) &&
      !isRedditHost(host);
}

/// §1364: the username Favourites answers for. The
/// page's [Client] can lag the active identity (a
/// guest client captured before sign-in, while the
/// header switcher already shows the named identity
/// — Okami's Hanime Gallery capture), so a named
/// active identity on the same host wins over a
/// guest client; a named client always wins, and a
/// different host never lends its username.
String? effectiveFavouritesUsername({
  required String? clientUsername,
  required String clientHost,
  required String? identityUsername,
  required String identityHost,
}) {
  final String? client = clientUsername?.trim();
  if (client != null && client.isNotEmpty) return client;
  final String? identity = identityUsername?.trim();
  if (identity == null || identity.isEmpty) return null;
  String bare(String host) =>
      Uri.tryParse(host)?.host.toLowerCase() ?? host.toLowerCase();
  return bare(clientHost) == bare(identityHost) ? identity : null;
}

bool sourceHasFavouritesSection(String host, {Map<String, String>? headers}) {
  final JsonGallerySpec? spec = jsonGallerySpecForHost(host);
  if (spec != null) return spec.hasFavourites || spec.hasLikes;
  if (isKomgaIdentity(headers)) return false;
  if (isCustomHostGalleryHost(host) && !isEhentaiFamilyHost(host)) {
    return false;
  }
  // §720: MangaDex has no likes/favourites (Okami
  // 2026-12-19) — no Favourites section; Bookmarks and
  // the Library Status button replace it.
  if (isMangaDexHost(host)) return false;
  // §1014: nhentai account favourites wired (HAR
  // `GET /api/v2/favorites`); section shows, guest
  // gets the sign-in hint from the read.
  // §993/§1007: no account favourites wired.
  if (isVerComicsPornoHost(host) || isVerMangaPornoHost(host)) {
    return false;
  }
  // §1188: Nyiff has no account favourites.
  if (isNyiffHost(host)) return false;
  // §1280: LionWebsite has no account favourites.
  if (isLionWebsiteHost(host)) return false;
  // §1280: Yiff Party has no account favourites.
  if (isYiffPartyHost(host)) return false;
  // §1097: Hanimu manga has no account favourite;
  // no Favourites section, Bookmarks lists.
  if (isHanimuHost(host)) return false;
  // §1364 (Okami 2027-01-01 10:00 CST PC Gallery:
  // «En hanime de gallery me sigue detectando como
  // guest despues de iniciar sesion»): Hanime
  // community images have no account like/favourite
  // (§669 _throwIfHanime, Bookmarks instead), yet
  // the Favourites entry showed and landed on the
  // anonymous dead page under a named identity.
  // No Favourites section in Gallery; Bookmarks
  // lists, like Hanimu/Nyiff. The Streaming face
  // keeps its own account surfaces untouched.
  if (isHanimeHost(host)) return false;
  // §1215 (Okami 2026-12-30 13:41 CST PC Manga:
  // «Y no tiene sección de favoritos»): MyGallery
  // account favourites are wired now — `fav:me`
  // follows the favourites link the site's own nav
  // serves in the seeded hidden page — so the
  // Favourites section shows beside Bookmarks
  // (supersedes §1008 heart-writes-only).
  // §703: Rule34/Kurosearch favourites are local in the
  // app (§687) — the menu entry must show (Okami
  // 2026-12-18 20:57 CST: no Favourites in the menu).
  return !isTwitterHost(host) &&
      !isYerfHost(host) &&
      !isAnthroArtHost(host) &&
      !isFursuitDbHost(host) &&
      !isFurPicHost(host) &&
      !isRedditHost(host);
}

/// §430: whether a Gallery source can hold audio/video at
/// all. Every Multimedia surface (sources sheet, New
/// Submissions, Timeline and Gallery Favourites) only
/// lists/asks sources that can answer with music or
/// video. E-Hentai/ExHentai (galleries only), Tailspace
/// (comics), shop/character/image-only sources and
/// Custom/Dev Host galleries stay out (Okami,
/// 2026-12-15).
bool sourceHasAudioVideoContent(String host, {Map<String, String>? headers}) {
  if (isKomgaIdentity(headers)) return false;
  if (isEhentaiFamilyHost(host) ||
      isNhentaiHost(host) ||
      isVerComicsPornoHost(host) ||
      isVerMangaPornoHost(host) ||
      isNyiffHost(host) ||
      isLionWebsiteHost(host) ||
      isYiffPartyHost(host) ||
      isTailspaceHost(host) ||
      isFanboxHost(host) ||
      isBoothHost(host) ||
      isItchHost(host) ||
      isFListHost(host) ||
      isYerfHost(host) ||
      isAnthroArtHost(host) ||
      isFursuitDbHost(host) ||
      isFurPicHost(host)) {
    return false;
  }
  // §482: Sheezy.Art preset carries <audio> and <video>
  // artwork types, unlike the Custom Host galleries.
  if (isCustomHostGalleryHost(host) && !isSheezyHost(host)) {
    return false;
  }
  return true;
}

/// §430: exact Music/Video capability of a Gallery
/// source, for the Multimedia source label and actions.
/// FurAffinity, SoFurry, Inkbunny and Weasyl carry both
/// music and video submissions; the other compatible
/// Gallery sources (boorus, Derpibooru/Philomena,
/// DeviantArt, Bluesky, Pixiv ugoira, Rule34, Itaku,
/// WildDream) are video-only. Null = not a Multimedia
/// source at all.
({bool music, bool video})? sourceAudioVideoCapabilities(
  String host, {
  Map<String, String>? headers,
}) {
  if (!sourceHasAudioVideoContent(host, headers: headers)) return null;
  final bool music =
      isFurAffinityHost(host) ||
      isSoFurryHost(host) ||
      isInkbunnyHost(host) ||
      isWeasylHost(host) ||
      // §874: Newgrounds audio sections (Music/Voice/
      // Podcasts) are real music content.
      isNewgroundsHost(host) ||
      isSheezyHost(host);
  return (music: music, video: true);
}

/// §456/§457: server-side type query for one Gallery
/// source inside Multimedia Music/Video New/Hot. Asking
/// for the unfiltered newest page and filtering locally
/// showed Inkbunny/SoFurry Music empty (music is rare in
/// the newest page, Okami 2026-12-15); each source that
/// can filter by type on the server is asked for that
/// type directly, reusing the Gallery chip tokens.
/// Empty = no known server filter; the local filter +
/// auto-load paging still applies.
String multimediaGalleryTypeQuery(String host, {required bool music}) {
  if (music) {
    if (isSheezyHost(host)) return 'category:audio';
    if (isSoFurryHost(host)) return 'category:music';
    if (isFurAffinityHost(host) ||
        isInkbunnyHost(host) ||
        isNewgroundsHost(host)) {
      return 'type:music';
    }
    return '';
  }
  if (isSheezyHost(host)) return 'category:video';
  if (isSoFurryHost(host)) return 'category:video';
  if (isPhilomenaHost(host)) return 'animated:true';
  if (isDanbooruUploadHost(host)) return 'filetype:webm';
  if (isFurAffinityHost(host) ||
      isInkbunnyHost(host) ||
      isDeviantArtHost(host) ||
      isPixivHost(host) ||
      isPixivR18Host(host) ||
      isWildDreamHost(host) ||
      // §553: Itaku maps type:video to is_video server-side
      // and Rule34 filters it locally across raw pages.
      isItakuHost(host) ||
      isNewgroundsHost(host) ||
      isRule34Host(host)) {
    return 'type:video';
  }
  return '';
}

/// §552/§553: the media queries one Gallery source is
/// asked for inside Multimedia New Submissions/Timeline/
/// Favourites — Music only from music-capable sources
/// (Derpibooru/e621 are never asked for music, so they
/// cannot paint Music error cards), Video from every
/// video-capable source, each with its server-side type
/// query so SoFurry/Inkbunny music and every source's
/// video actually load instead of filtering an unfiltered
/// first page locally. [musicOnly] narrows to one section
/// (the per-source Music/Video page); null asks both.
/// Empty query = no server filter known (Weasyl music,
/// Bluesky/Weasyl video): the caller pages deeper and
/// filters locally.
List<({bool music, String query})> multimediaMediaQueries(
  String host, {
  Map<String, String>? headers,
  bool? musicOnly,
}) {
  final ({bool music, bool video})? capabilities = sourceAudioVideoCapabilities(
    host,
    headers: headers,
  );
  if (capabilities == null) return const [];
  return [
    if (capabilities.music && musicOnly != false)
      (music: true, query: multimediaGalleryTypeQuery(host, music: true)),
    if (capabilities.video && musicOnly != true)
      (music: false, query: multimediaGalleryTypeQuery(host, music: false)),
  ];
}

/// §430: the exact labels under a Gallery account in
/// Multimedia — Music and Video are always separate
/// labels (`Music source`, `Video source`), never a
/// combined label. Empty when the source does not
/// belong in Multimedia.
List<String> sourceMultimediaLabels(
  String host, {
  Map<String, String>? headers,
}) {
  final ({bool music, bool video})? capabilities = sourceAudioVideoCapabilities(
    host,
    headers: headers,
  );
  if (capabilities == null) return const [];
  return [
    if (capabilities.music) 'Music source',
    if (capabilities.video) 'Video source',
  ];
}

/// §355: Follows list exists only with a real follows
/// listing (or, for Dev Tools, an assigned endpoint).
bool sourceHasFollowsSection(String host) {
  final JsonGallerySpec? spec = jsonGallerySpecForHost(host);
  if (spec != null) return spec.hasFollows;
  return followedSectionForHost(host).visible;
}

/// §355: Post/Comic Updates exist only with a real
/// followed-posts listing (Dev Tools: assigned endpoint).
bool sourceHasPostUpdatesSection(String host) {
  final JsonGallerySpec? spec = jsonGallerySpecForHost(host);
  if (spec != null) return spec.hasPostUpdates;
  return followedSectionForHost(host).visible;
}

/// §463: which account buttons one Gallery source shows
/// inside Multimedia Music/Video. A capability the source
/// does not have is omitted entirely — never a greyed-out
/// Follows/Favourites button and never an explanatory
/// banner above the grid (Okami, 2026-12-15, e621 Video).
/// Local Bookmarks are not a source capability and stay
/// available either way.
({bool follows, bool favourites}) multimediaGallerySourceCapabilities(
  String host, {
  Map<String, String>? headers,
}) => (
  follows: followedSectionForHost(host).visible,
  favourites: sourceHasFavouritesSection(host, headers: headers),
);

/// §650: whether the drawer section at [path] exists on
/// the source/account being switched to. Switching source
/// keeps the current section (Home stays Home, New stays
/// New, Subscriptions stays Subscriptions); only a
/// section the new source does not have — Follows/Post
/// Updates on a tag board, Profile/Favourites as guest,
/// Pixiv-only New/R-18 tabs, Yerf Artists — falls back
/// to Home. Mode sections (Creator/Fiction/Feeds/
/// Multimedia) do not depend on the Gallery source, so
/// they always stay.
bool gallerySectionAvailableForSource(
  String path, {
  required String host,
  String? username,
  Map<String, String>? headers,
  bool hideNsfw = false,
}) {
  final bool signedIn = username != null && username.isNotEmpty;
  switch (path) {
    case '/newest-followed':
    case '/comic-updates':
      return signedIn &&
          sourceHasPostUpdatesSection(host) &&
          !(isPixivR18Host(host) && hideNsfw);
    case '/follows':
      return signedIn &&
          sourceHasFollowsSection(host) &&
          !(isPixivR18Host(host) && hideNsfw);
    case '/r18-new':
    case '/r18-following':
    case '/r18-rankings':
      return isPixivR18Host(host) && !hideNsfw;
    case '/newest-by-users':
      return isPixivHost(host) && !(isPixivR18Host(host) && hideNsfw);
    case '/yerf/artists':
      return isYerfHost(host);
    case '/profile':
      if (!sourceHasProfileSection(host, headers: headers)) return false;
      final String owner =
          JsonGallerySpecs.instance.forHost(host)?.profileArtist ?? '';
      return signedIn || owner.isNotEmpty;
    case '/favorites':
      return signedIn && sourceHasFavouritesSection(host, headers: headers);
    default:
      return true;
  }
}
