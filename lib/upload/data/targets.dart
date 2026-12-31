import 'dart:io';

import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/upload/data/content_type.dart';
import 'package:e1547/upload/data/multi.dart';
import 'package:e1547/upload/data/tumblr.dart';
import 'package:e1547/upload/data/pawpalz.dart';

/// Whether [identity] belongs in Submit's target list at all.
///
/// §651: Yerf is a frozen repository and anthro.art is
/// invite-only, so both are omitted entirely rather than
/// shown disabled. Pixiv R-18 is the same Pixiv account as
/// general Pixiv, so only the general Pixiv identity is
/// listed and the R-18 duplicate is omitted.
bool isUploadTargetListed(Identity identity) =>
    !isYerfHost(identity.host) &&
    !isAnthroArtHost(identity.host) &&
    !isPixivR18Host(identity.host) &&
    // §661: MangaDex is a read-only guest source.
    !isMangaDexHost(identity.host) &&
    // §673 auth matrix: read-only sources never imply
    // publishing — Hanime (no API), Rule34 Kurosearch,
    // BOOTH/itch.io shops stay out of Submit entirely.
    !isHanimeHost(identity.host) &&
    // §689: Pawchive archive only reads in the app.
    !isPawchiveHost(identity.host) &&
    // §694: ToonKotsu only reads in the app.
    !isToonkotsuHost(identity.host) &&
    // §994: nhentai only reads in the app.
    !isNhentaiHost(identity.host) &&
    // §993/§1007: PanelPress archives only read.
    !isVerComicsPornoHost(identity.host) &&
    !isVerMangaPornoHost(identity.host) &&
    // §1188: Nyiff only reads in the app.
    !isNyiffHost(identity.host) &&
    // §1280: LionWebsite only reads in the app.
    !isLionWebsiteHost(identity.host) &&
    // §1280: Yiff Party only reads in the app.
    !isYiffPartyHost(identity.host) &&
    // §995: Comix only reads in the app.
    !isComixHost(identity.host) &&
    // §1011: BatCave only reads in the app.
    !isBatCaveHost(identity.host) &&
    // §1097: Hanimu manga only reads in the app.
    !isHanimuHost(identity.host) &&
    // §1008: galleries only read + favourite.
    !isMyGalleryHost(identity.host) &&
    // §678: Yerf VCL's API only reads; uploading happens
    // on the site, so it never implies publishing here.
    !isYerfVclHost(identity.host) &&
    // §679: IWIFTP file archive only reads.
    !isIwiftpHost(identity.host) &&
    !isRule34Host(identity.host) &&
    !isBoothHost(identity.host) &&
    !isItchHost(identity.host);

/// The identities Submit may list as targets, in their original
/// order and with Yerf / anthro.art / Pixiv R-18 removed
/// completely.
List<Identity> uploadTargetIdentities(Iterable<Identity> identities) =>
    identities.where(isUploadTargetListed).toList();

/// Whether [host] has source-specific Submit fields, a panel or
/// equivalents worth revealing when its account is selected,
/// even when its upload route is not wired or the current
/// content type cannot be sent there yet.
bool hasUploadPreparationPanel(String host) =>
    isPhilomenaHost(host) ||
    isDanbooruUploadHost(host) ||
    isFurAffinityHost(host) ||
    isBlueskyHost(host) ||
    isDeviantArtHost(host) ||
    isPixivHost(host) ||
    isItakuHost(host) ||
    isFanboxHost(host) ||
    isWildDreamHost(host) ||
    isFListHost(host) ||
    isSheezyHost(host) ||
    isTumblrHost(host) ||
    isNewgroundsHost(host) ||
    isPawpalzHost(host) ||
    isSoFurryHost(host) ||
    isInkbunnyHost(host) ||
    isWeasylHost(host);

/// Whether [identity] can be selected in Submit's visible
/// selection list (§651). Selection reveals only that source's
/// fields/panel/equivalents; it does not make a blocked source
/// uploadable — [isEligibleUploadTarget] still decides what an
/// upload actually sends to. e926 keeps its §643 rule: with a
/// non-Safe rating it is not selectable at all, and Safe is
/// never forced silently.
bool isUploadTargetSelectable(
  Identity identity, {
  UploadContentType contentType = UploadContentType.artwork,
  bool multiUpload = false,
  String rating = 'safe',
}) {
  if (!isUploadTargetListed(identity)) return false;
  if (isE926Host(identity.host) && rating != 'safe') return false;
  return hasUploadPreparationPanel(identity.host) ||
      isEligibleUploadTarget(
        identity,
        contentType: contentType,
        multiUpload: multiUpload,
        rating: rating,
      );
}

/// The listed identities the user selected for Submit details,
/// in list order. Unselected sources contribute no fields,
/// panels or equivalents (§651).
List<Identity> uploadSelectedIdentities(
  Iterable<Identity> identities,
  Set<int> selectedIds,
) => uploadTargetIdentities(
  identities,
).where((identity) => selectedIds.contains(identity.id)).toList();

/// Whether one listed account can be an upload target right now,
/// and — when it cannot — the honest reason, shown next to the
/// disabled account on the Upload page instead of the account
/// silently missing from the list (the Furbooru/Bluesky/Pixiv
/// screenshot this sweep fixes: every listed account appears
/// under "Upload to", selectable or explained).
class UploadTargetGuard {
  const UploadTargetGuard.eligible() : eligible = true, reason = null;

  const UploadTargetGuard.blocked(this.reason) : eligible = false;

  final bool eligible;

  /// Why this account cannot upload, or `null` when it can.
  final String? reason;
}

/// The upload guard for [identity], sweeping every account source
/// the app knows:
///
/// - Philomena (Derpibooru, Tantabus, Furbooru) and Danbooru
///   family (e621, e926, blep.art): upload with the stored API
///   key; without one the account shows, blocked, saying so.
/// - FurAffinity: uploads with the website session.
/// - Bluesky: uploads with the app-password session; a guest
///   account shows, blocked, saying sign-in unlocks it.
/// - Pixiv: no upload — Pixiv offers no official upload API for
///   third-party apps, and the unofficial wrappers (azuline's
///   pixiv-api) authenticate with the official app's borrowed
///   client credential, which this app does not adopt. The
///   account shows, blocked, saying so; posting stays on
///   pixiv.net.
/// - DeviantArt: uploads through Sta.sh with the OAuth session,
///   but only when the granted scopes include `stash` (the
///   reconnect-with-upload-permission step in Edit account);
///   guest and read-only sign-ins show, blocked, saying so.
/// - Reddit, Twitter / X, anthro.art, db.fursuit.me,
///   WildDream, Tailspace and SoFurry: read-only in the app,
///   no upload (SoFurry upload exists in its API but is not
///   wired in this build).
/// - Any other host: upload is not supported there.
UploadTargetGuard uploadTargetGuard(
  Identity identity, {
  UploadContentType contentType = UploadContentType.artwork,

  /// §642: multi-upload/series on — sources that cannot take
  /// several files as one post/series are blocked from the
  /// upload with the reason.
  bool multiUpload = false,

  /// §643: chosen rating word. e926 is Safe-only: a
  /// non-Safe rating blocks it with the reason instead of
  /// silently forcing Safe.
  String rating = 'safe',
}) {
  final UploadTargetGuard account = _accountUploadGuard(identity);
  if (!account.eligible) {
    // §642: a multi-capable site whose route is not wired
    // (SoFurry/Inkbunny/Itaku) says so in multi mode instead
    // of the plain read-only line, so the missing HAR is
    // visible where it matters.
    if (multiUpload) {
      final String? multiBlock = uploadMultiBlockReason(
        identity.host,
        contentType,
      );
      if (multiBlock != null && multiBlock.contains('not wired')) {
        return UploadTargetGuard.blocked(multiBlock);
      }
    }
    return account;
  }
  final String? block = uploadContentTypeBlockReason(
    identity.host,
    contentType,
  );
  if (block != null) return UploadTargetGuard.blocked(block);
  if (isE926Host(identity.host) && rating != 'safe') {
    return const UploadTargetGuard.blocked(
      'e926 only allows Safe uploads — Explicit, '
      'Questionable and Suggestive cannot be selected '
      'with e926. Choose Safe or deselect e926; the '
      'rating is never changed for you.',
    );
  }
  if (multiUpload) {
    final String? multiBlock = uploadMultiBlockReason(
      identity.host,
      contentType,
    );
    if (multiBlock != null) return UploadTargetGuard.blocked(multiBlock);
  }
  return account;
}

UploadTargetGuard _accountUploadGuard(Identity identity) {
  final String host = identity.host;
  if (isPhilomenaHost(host)) {
    return philomenaApiKey(identity.headers) != null
        ? const UploadTargetGuard.eligible()
        : const UploadTargetGuard.blocked(
            'Needs an API key to upload — add one in Edit account.',
          );
  }
  if (isDanbooruUploadHost(host)) {
    return parseBasicAuth(identity.headers?[HttpHeaders.authorizationHeader]) !=
            null
        ? const UploadTargetGuard.eligible()
        : const UploadTargetGuard.blocked(
            'Needs an API key to upload — add one in Edit account.',
          );
  }
  if (isFurAffinityHost(host)) {
    return hasFurAffinitySession(identity.headers)
        ? const UploadTargetGuard.eligible()
        : const UploadTargetGuard.blocked(
            'Needs a website session to upload — connect it in '
            'Edit account.',
          );
  }
  if (isBlueskyHost(host)) {
    return hasBlueskySession(identity.headers)
        ? const UploadTargetGuard.eligible()
        : const UploadTargetGuard.blocked(
            'Guest account — sign in with an app password in '
            'Edit account to upload.',
          );
  }
  if (isFanboxHost(host)) {
    return const UploadTargetGuard.blocked(
      'FANBOX upload is not wired in the app yet — the '
      'FANBOX panel prepares Blog/Image/File/Text/'
      'Video-music details for manual posting; a '
      'sanitized HAR of the create-post flow wires it.',
    );
  }
  if (isPixivHost(host)) {
    return const UploadTargetGuard.blocked(
      'Upload is not available: Pixiv has no official upload '
      'API for third-party apps, and the app does not use '
      'borrowed credentials. Post from pixiv.net.',
    );
  }
  if (isDeviantArtHost(host)) {
    final DeviantArtSession? session = deviantArtSessionFromHeaders(
      identity.headers,
    );
    if (session == null) {
      return const UploadTargetGuard.blocked(
        'Guest account — sign in with DeviantArt OAuth in Edit '
        'account to upload.',
      );
    }
    if (!session.canUpload) {
      return const UploadTargetGuard.blocked(
        'Signed in read-only — reconnect with upload permission '
        'in Edit account to upload.',
      );
    }
    return const UploadTargetGuard.eligible();
  }
  if (isFListHost(host)) {
    return const UploadTargetGuard.blocked(
      'F-List character creation is not wired in the app '
      'yet — the F-List panel prepares the character for '
      'manual posting; a sanitized HAR of the '
      'create-character flow wires it.',
    );
  }
  if (isSheezyHost(host)) {
    return const UploadTargetGuard.blocked(
      'Sheezy.Art upload is not wired in the app yet — '
      'the Sheezy panel prepares Journal/Literature/'
      'Artwork for manual posting; a sanitized HAR of '
      'the submit flow wires it.',
    );
  }
  if (isTumblrHost(host)) {
    return const UploadTargetGuard.blocked(
      'Tumblr posting needs your own registered Tumblr '
      'app (OAuth), never asked for in chat and never '
      'embedded — the Tumblr panel prepares the post; '
      'the blog RSS already works in Feeds.',
    );
  }
  if (isPawpalzHost(host)) {
    return const UploadTargetGuard.blocked(
      'PawPalz (18+) posting is not wired yet — no '
      'public API/RSS was found; the PawPalz panel '
      'prepares post/story/photo/video/poll with the '
      'manual website session; a sanitized HAR wires it.',
    );
  }
  if (isNewgroundsHost(host)) {
    return const UploadTargetGuard.blocked(
      'Newgrounds upload is not wired in the app yet — '
      'the Newgrounds panel prepares Game/Animation/'
      'Audio/Art/Dump/Blog (own work only) for manual '
      'posting; a sanitized HAR wires it.',
    );
  }
  if (isWildDreamHost(host)) {
    return const UploadTargetGuard.blocked(
      'WildDream upload is not wired in the app yet — the '
      'WildDream panel prepares Artwork/Collection Comic/'
      'Article/Video details for manual posting; a '
      'sanitized HAR of the submit flow wires it.',
    );
  }
  if (isBoothHost(host)) {
    return const UploadTargetGuard.blocked(
      'BOOTH is a shop, not an art page — no Submit; '
      'products are managed on BOOTH.',
    );
  }
  if (isItchHost(host)) {
    return const UploadTargetGuard.blocked(
      'itch.io publishing is apps/games and stays out '
      'of Submit — publish on itch.io.',
    );
  }
  if (isRedditHost(host) ||
      isTwitterHost(host) ||
      isAnthroArtHost(host) ||
      isInkbunnyHost(host) ||
      isRule34Host(host) ||
      isFursuitDbHost(host) ||
      isReadOnlyCustomHostGalleryHost(host) ||
      isSoFurryHost(host)) {
    return const UploadTargetGuard.blocked(
      'Read-only source in the app — no upload.',
    );
  }
  return const UploadTargetGuard.blocked(
    'Upload is not supported for this host.',
  );
}

/// Whether [identity] can be selected as an upload target
/// for [contentType] (§640: incompatible types block the
/// upload with the reason, never silently).
bool isEligibleUploadTarget(
  Identity identity, {
  UploadContentType contentType = UploadContentType.artwork,
  bool multiUpload = false,
  String rating = 'safe',
}) => uploadTargetGuard(
  identity,
  contentType: contentType,
  multiUpload: multiUpload,
  rating: rating,
).eligible;
