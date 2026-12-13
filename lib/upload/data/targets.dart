import 'dart:io';

import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';

/// Whether one account can be an upload target right now, and —
/// when it cannot — the honest reason, shown next to the disabled
/// account on the Upload page instead of the account silently
/// missing from the list (the Furbooru/Bluesky/Pixiv screenshot
/// this sweep fixes: every account the user added appears under
/// "Upload to", selectable or explained).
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
/// - Reddit, Twitter / X, Yerf, anthro.art, db.fursuit.me,
///   WildDream, Tailspace and SoFurry: read-only in the app,
///   no upload (SoFurry upload exists in its API but is not
///   wired in this build).
/// - Any other host: upload is not supported there.
UploadTargetGuard uploadTargetGuard(Identity identity) {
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
  if (isRedditHost(host) ||
      isTwitterHost(host) ||
      isYerfHost(host) ||
      isAnthroArtHost(host) ||
      isInkbunnyHost(host) ||
      isRule34Host(host) ||
      isFursuitDbHost(host) ||
      isWildDreamHost(host) ||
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

/// Whether [identity] can be selected as an upload target.
bool isEligibleUploadTarget(Identity identity) =>
    uploadTargetGuard(identity).eligible;
