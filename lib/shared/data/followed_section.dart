import 'package:e1547/shared/data/anthroart.dart';
import 'package:e1547/shared/data/bluesky.dart';
import 'package:e1547/shared/data/booth.dart';
import 'package:e1547/shared/data/custom_hosts.dart';
import 'package:e1547/shared/data/deviantart.dart';
import 'package:e1547/shared/data/ehentai.dart';
import 'package:e1547/shared/data/furaffinity.dart';
import 'package:e1547/shared/data/furpic.dart';
import 'package:e1547/shared/data/fursuitdb.dart';
import 'package:e1547/shared/data/inkbunny.dart';
import 'package:e1547/shared/data/itaku.dart';
import 'package:e1547/shared/data/itch.dart';
import 'package:e1547/shared/data/json_gallery.dart';
import 'package:e1547/shared/data/komga.dart';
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
  if (isTailspaceHost(host)) {
    // §336 HAR: personal feed grid (browse-feed) is Post
    // Updates; Tailspace stays a Custom Host, no preset.
    return const FollowedSection(
      FollowedSectionKind.listing,
      sourceName: 'Tailspace',
      tags: 'tailspace:feed',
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
  return !isTwitterHost(host) &&
      !isYerfHost(host) &&
      !isAnthroArtHost(host) &&
      !isFursuitDbHost(host) &&
      !isFurPicHost(host) &&
      !isRule34Host(host) &&
      !isRedditHost(host) &&
      !isItchHost(host);
}

bool sourceHasFavouritesSection(String host, {Map<String, String>? headers}) {
  final JsonGallerySpec? spec = jsonGallerySpecForHost(host);
  if (spec != null) return spec.hasFavourites || spec.hasLikes;
  if (isKomgaIdentity(headers)) return false;
  if (isCustomHostGalleryHost(host) && !isEhentaiFamilyHost(host)) {
    return false;
  }
  return !isTwitterHost(host) &&
      !isYerfHost(host) &&
      !isAnthroArtHost(host) &&
      !isFursuitDbHost(host) &&
      !isFurPicHost(host) &&
      !isRule34Host(host) &&
      !isRedditHost(host) &&
      !isItchHost(host);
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
  if (isCustomHostGalleryHost(host)) {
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
      isWeasylHost(host);
  return (music: music, video: true);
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
