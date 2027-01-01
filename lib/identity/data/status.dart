import 'dart:io';

import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';

/// Setup state of an identity, shown as a colored dot on its favicon
/// in the source switcher.
///
/// Local state only — no network calls: whether a stored key is still
/// valid can only be proven by asking the site, which the switcher
/// must not do every time it opens.
enum IdentityStatus {
  /// Fully set up: signed in, and (on a Philomena host) the website
  /// session for likes and votes is connected. Twitter is
  /// guest-only, so a Twitter identity is always fully set up.
  ok,

  /// Works, but a step is missing: a guest identity (no sign-in), or
  /// a Philomena account with an API key but no website session, so
  /// likes and votes will not sync. FurAffinity is login-only, so a
  /// FurAffinity account without a website session is always a
  /// warning, never green.
  warning,

  /// Broken: the account claims a username but has no API key stored.
  error,
}

/// The status to show for [identity] once an availability check
/// has run: a Twitter identity whose configured Nitter instance did
/// not answer drops from [IdentityStatus.ok] to
/// [IdentityStatus.warning] — search is dead even though the trends
/// home (FxTwitter) still loads, so the dot must not stay green.
/// A FurAffinity identity whose probe reported an expired session
/// or a challenge drops the same way — the stored `a` + `b` look
/// fine locally, but the site says the session is dead, so the dot
/// must not stay green either.
///
/// [nitterAvailable] is the result of the last check
/// (`AccountClient.nitterAvailable`): `null` means it has not been
/// checked yet and the local status stands. [furAffinityAvailable]
/// is the same for FurAffinity (`AccountClient.furAffinityAvailable`).
/// This stays a pure function of stored state plus the check result:
/// the check itself lives in `AccountClient.available`, never here,
/// because [identityStatus] must not do network (round 8 design).
/// Non-Twitter identities are never downgraded by the Nitter
/// result, and non-FurAffinity identities never by the FA result.
IdentityStatus identityStatusWithAvailability(
  Identity identity, {
  bool? nitterAvailable,
  bool? fxTwitterAvailable,
  bool? furAffinityAvailable,
  bool? blueskyAvailable,
  bool? pixivAvailable,
  bool? redditAvailable,
  bool? fursuitDbAvailable,
}) {
  final IdentityStatus status = identityStatus(identity);
  if (status == IdentityStatus.ok &&
      isTwitterHost(identity.host) &&
      (nitterAvailable == false || fxTwitterAvailable == false)) {
    return IdentityStatus.warning;
  }
  if (status == IdentityStatus.ok &&
      isFurAffinityHost(identity.host) &&
      furAffinityAvailable == false) {
    return IdentityStatus.warning;
  }
  if (status == IdentityStatus.ok &&
      isBlueskyHost(identity.host) &&
      blueskyAvailable == false) {
    return IdentityStatus.warning;
  }
  if (status == IdentityStatus.ok &&
      isPixivHost(identity.host) &&
      pixivAvailable == false) {
    return IdentityStatus.warning;
  }
  if (status == IdentityStatus.ok &&
      isRedditHost(identity.host) &&
      redditAvailable == false) {
    return IdentityStatus.warning;
  }
  if (status == IdentityStatus.ok &&
      isFursuitDbHost(identity.host) &&
      fursuitDbAvailable == false) {
    return IdentityStatus.warning;
  }
  return status;
}

/// The setup state of [identity], from its stored headers only.
IdentityStatus identityStatus(Identity identity) {
  if (isTwitterHost(identity.host)) {
    // Twitter is guest-only: there is no sign-in, so a guest
    // identity is fully set up.
    return IdentityStatus.ok;
  }
  if (isDeviantArtHost(identity.host)) {
    // DeviantArt has both modes: guest is a complete setup
    // (RSS reads), signed-in is complete while its OAuth tokens
    // are stored. A username without tokens is an expired
    // session waiting for re-login — a warning, never an error,
    // because guest browsing still works.
    if (identity.username == null) return IdentityStatus.ok;
    return hasDeviantArtSession(identity.headers)
        ? IdentityStatus.ok
        : IdentityStatus.warning;
  }
  if (isFListHost(identity.host)) {
    // §680: no guest — Anonymous is incomplete, sign-in
    // is the setup (warning, not error: import by public
    // profile link still works).
    if (identity.username == null) return IdentityStatus.warning;
    return hasFListSession(identity.headers)
        ? IdentityStatus.ok
        : IdentityStatus.warning;
  }
  final JsonGallerySpec? jsonSpec = jsonGallerySpecForHost(identity.host);
  if (jsonSpec != null && jsonSpec.needsSignIn) {
    // §354: guest is complete; a named identity is
    // complete only with its configured credential(s).
    if (identity.username == null) return IdentityStatus.ok;
    return jsonGallerySignedIn(jsonSpec, identity.headers)
        ? IdentityStatus.ok
        : IdentityStatus.warning;
  }
  if (isCustomHostWebsiteSessionHost(identity.host)) {
    // Guest is a complete setup; a named identity is complete
    // while its website session is stored, otherwise warning.
    if (identity.username == null) return IdentityStatus.ok;
    return hasCustomHostSession(identity.headers)
        ? IdentityStatus.ok
        : IdentityStatus.warning;
  }
  if (isKomgaIdentity(identity.headers)) {
    // No guest mode: complete only with the own API key.
    return (komgaApiKey(identity.headers)?.isNotEmpty ?? false)
        ? IdentityStatus.ok
        : IdentityStatus.warning;
  }
  if (isItakuHost(identity.host)) {
    if (identity.username == null) return IdentityStatus.ok;
    return hasItakuSession(identity.headers)
        ? IdentityStatus.ok
        : IdentityStatus.warning;
  }
  if (isWildDreamHost(identity.host)) {
    // WildDream has both modes: guest is a complete setup
    // (public reads), signed-in is complete while its
    // website session is stored. A username without a
    // session is a warning, never an error, because guest
    // browsing still works.
    if (identity.username == null) return IdentityStatus.ok;
    return hasWildDreamSession(identity.headers)
        ? IdentityStatus.ok
        : IdentityStatus.warning;
  }
  if (isRule34Host(identity.host)) {
    // No guest API: complete only with user_id + own key.
    return identity.username != null &&
            (identity.headers?[rule34ApiKeyHeader]?.isNotEmpty ?? false)
        ? IdentityStatus.ok
        : IdentityStatus.warning;
  }
  if (isInkbunnyHost(identity.host)) {
    // Guest is complete; a username without a stored API
    // sid (§758) is a warning (guest browsing still works).
    if (identity.username == null) return IdentityStatus.ok;
    return inkbunnySidFromHeaders(identity.headers) != null
        ? IdentityStatus.ok
        : IdentityStatus.warning;
  }
  if (isWeasylHost(identity.host)) {
    // §680: guest is complete (public frontpage/API);
    // named needs its API key or website session.
    if (identity.username == null) return IdentityStatus.ok;
    return weasylApiKeyForIdentity(identity.username, identity.headers) !=
                null ||
            hasWeasylSession(identity.headers)
        ? IdentityStatus.ok
        : IdentityStatus.warning;
  }
  if (isYerfVclHost(identity.host)) {
    // §680: guest is complete (public API reads); a named
    // identity is complete with its validated API key,
    // otherwise a warning — guest browsing still works.
    if (identity.username == null) return IdentityStatus.ok;
    return yerfVclApiKey(identity.headers) != null
        ? IdentityStatus.ok
        : IdentityStatus.warning;
  }
  if (isItchHost(identity.host)) {
    if (identity.username == null) return IdentityStatus.ok;
    return itchApiKey(identity.headers) != null
        ? IdentityStatus.ok
        : IdentityStatus.warning;
  }
  if (sourceWebsiteSessionOnly(identity.host)) {
    // §733: MangaDex/ToonKotsu and sisters sign in by
    // the embedded website session only — the saved
    // session (web-storage token / session cookie in
    // headers, the same proof Edit account's session
    // section reads) IS the sign-in. Without this
    // branch they fell to the generic Authorization
    // check and the source list marked Sign in while
    // Edit already offered Reconnect. Guest is
    // complete except login-required sources.
    // §761: a saved session counts even when the
    // identity carries no username (PawPalz capture
    // saves the session without one).
    if (hasCustomHostSession(identity.headers)) {
      return IdentityStatus.ok;
    }
    if (identity.username == null) {
      return identityLoginRequired(identity)
          ? IdentityStatus.warning
          : IdentityStatus.ok;
    }
    return IdentityStatus.warning;
  }
  if (isPawchiveHost(identity.host)) {
    // §689: guest reads are complete; the optional
    // website session only adds account favorites.
    return IdentityStatus.ok;
  }
  if (sourceGuestOnly(identity.host) || isBoothHost(identity.host)) {
    // §1038: HentaiDB, Yerf, anthro.art, db.fursuit.me,
    // FurPic and IWIFTP are guest-only: there is no
    // sign-in, so a guest identity is fully set up.
    return IdentityStatus.ok;
  }
  if (isSoFurryHost(identity.host)) {
    // SoFurry has both modes: guest is a complete setup
    // (public author/likes/folder/detail reads), signed-in is
    // complete while its PAT/OAuth tokens are stored. A
    // username without tokens is a warning, never an error,
    // because guest browsing still works.
    if (identity.username == null) return IdentityStatus.ok;
    return hasSoFurrySession(identity.headers)
        ? IdentityStatus.ok
        : IdentityStatus.warning;
  }
  if (isRedditHost(identity.host)) {
    // Reddit has both modes: guest is a complete setup (public
    // JSON where Reddit serves it), signed-in is complete while
    // the website session is stored. A username without a
    // session is a warning, never an error, because guest
    // browsing may still work.
    if (identity.username == null) return IdentityStatus.ok;
    return hasRedditSession(identity.headers)
        ? IdentityStatus.ok
        : IdentityStatus.warning;
  }
  if (isBlueskyHost(identity.host)) {
    // Bluesky has both modes: guest is a complete setup (public
    // reads), and a signed-in identity is complete while its
    // session tokens are stored. A username without tokens is an
    // expired session waiting for re-login — a warning, never an
    // error, because guest browsing still works.
    if (identity.username == null) return IdentityStatus.ok;
    return hasBlueskySession(identity.headers)
        ? IdentityStatus.ok
        : IdentityStatus.warning;
  }
  if (isPixivHost(identity.host)) {
    // Pixiv has both modes: guest is complete (public works),
    // signed-in is complete while the website session is stored.
    // A username without a session is a warning, never an error,
    // because guest browsing still works.
    if (identity.username == null) return IdentityStatus.ok;
    return hasPixivSession(identity.headers)
        ? IdentityStatus.ok
        : IdentityStatus.warning;
  }
  if (identity.username == null) return IdentityStatus.warning;
  if (isPhilomenaHost(identity.host)) {
    if (philomenaApiKey(identity.headers) == null) {
      return IdentityStatus.error;
    }
    if (!hasPhilomenaWebSession(identity.headers)) {
      return IdentityStatus.warning;
    }
    return IdentityStatus.ok;
  }
  if (isFurAffinityHost(identity.host)) {
    // FurAffinity has no API key and no guest browsing: the `a` +
    // `b` website session cookies are the whole login, so a missing
    // session is a warning (sign-in required), never an error.
    if (!hasFurAffinitySession(identity.headers)) {
      return IdentityStatus.warning;
    }
    return IdentityStatus.ok;
  }
  if (identity.headers?[HttpHeaders.authorizationHeader] == null) {
    return IdentityStatus.error;
  }
  return IdentityStatus.ok;
}

/// §1156: whether a website session is already stored for
/// [identity], whatever source family it belongs to — the
/// shared proof behind the capture pages' "already saved"
/// banner and the SessionDetect `stored=` leg. Picarto was
/// one of the few that showed its saved session on reopening
/// sign-in (Okami 2026-12-29 13:12 CST); every web-session
/// source now answers through here instead of a per-source
/// banner. Stored is not verified: only the live page proof
/// lights Confirm, and leaving capture without Confirm
/// keeps this session untouched.
bool hasStoredWebsiteSession(Identity identity) {
  final Map<String, String>? headers = identity.headers;
  if (isFurAffinityHost(identity.host)) {
    return hasFurAffinitySession(headers);
  }
  if (isPhilomenaHost(identity.host)) {
    return hasPhilomenaWebSession(headers);
  }
  // §1303 (Okami 2026-12-31 13:11 CST, PC + log): BOOTH
  // Favorites/like 401 with hidden seeded=0 while the
  // sign-in page bannered a saved session and
  // SessionDetect said stored=present — the stored proof
  // was Pixiv's PHPSESSID, but the jar held no plaza
  // session at all. Same account, distinct session per
  // service (§1138): each family host answers for its
  // OWN cookie, never a sibling's.
  if (isBoothHost(identity.host)) {
    return hasPixivFamilySession(headers, 'booth.pm');
  }
  if (isFanboxHost(identity.host)) {
    return hasPixivFamilySession(headers, 'fanbox.cc');
  }
  if (isPixivHost(identity.host)) {
    return hasPixivSession(headers);
  }
  if (isRedditHost(identity.host)) return hasRedditSession(headers);
  if (isWildDreamHost(identity.host)) {
    return hasWildDreamSession(headers);
  }
  if (isFListHost(identity.host)) return hasFListSession(headers);
  if (isItakuHost(identity.host)) return hasItakuSession(headers);
  if (isWeasylHost(identity.host)) return hasWeasylSession(headers);
  if (isInkbunnyHost(identity.host)) {
    return hasInkbunnySession(headers);
  }
  if (isRule34Host(identity.host)) {
    return identity.username != null &&
        (headers?[rule34ApiKeyHeader]?.isNotEmpty ?? false);
  }
  // §1393: MangaDex Library sync is Bearer-only; a
  // cookie-only jar is not a saved session for it.
  if (isMangaDexHost(identity.host)) {
    return mangaDexHeadersHaveToken(headers);
  }
  // §1394: nhentai's session is its token cookies; an
  // age_verified-only jar is not a saved session.
  if (isNhentaiHost(identity.host)) {
    return nhentaiHeadersHaveToken(headers);
  }
  // Custom Host / Streaming / Manga web sessions (Picarto
  // included): cookies or web-storage saved by the manual
  // Confirm tap are the session.
  return hasCustomHostSession(headers);
}

/// §1158: stored website-session cookies for [identity], to
/// seed the capture WebView on Reconnect. The embedded jar is
/// per attempt, so without seeding the page opened on Log In
/// even though FluffyHoofs held a saved session (Okami
/// 2026-12-29 13:48 CST, FurAffinity). Values never log.
Map<String, String> storedWebsiteSessionCookies(Identity identity) {
  // §1314 amendment (Okami 2026-12-31 15:21 CST, PC log):
  // BOOTH capture SessionDetect stored=absent seeded=false
  // and Favorites hidden seeded=0 401, while the page
  // itself held the plaza cookie after manual sign-in.
  // The family jar can hold Pixiv/FANBOX cookies with no
  // plaza yet; gating seeding on the OWN cookie planted
  // nothing at all, so the capture opened guest and the
  // Pixiv SSO behind BOOTH sign-in never saw the saved
  // account. Seed the family jar whenever it holds any
  // family session; hasStoredWebsiteSession (banner /
  // stored= leg) still answers for the own cookie only.
  final bool family =
      isPixivHost(identity.host) ||
      isBoothHost(identity.host) ||
      isFanboxHost(identity.host);
  if (!hasStoredWebsiteSession(identity) &&
      // §1393: a tokenless MangaDex jar still seeds the
      // reconnect page, so it can open signed in and the
      // token capture (§1393 proof) can land.
      // §1394: same for a tokenless nhentai jar.
      !isMangaDexHost(identity.host) &&
      !isNhentaiHost(identity.host) &&
      !(family &&
          (hasPixivFamilySession(identity.headers, 'pixiv.net') ||
              hasPixivFamilySession(identity.headers, 'fanbox.cc') ||
              hasPixivFamilySession(identity.headers, 'booth.pm')))) {
    return const {};
  }
  return parseCookieHeader(
    identity.headers?[HttpHeaders.cookieHeader] ?? identity.headers?['Cookie'],
  );
}

/// §364 session problem shown in Accounts / source selector.
///
/// Honest local classification only: a stored session that
/// expired server-side cannot be known without asking the
/// source (the active identity's availability check covers
/// that where wired). Guest identities and guest-only /
/// read-only sources never warn: Anonymous is a complete
/// setup there, not a problem.
enum IdentitySessionIssue { none, missing, incomplete }

bool identityIsGuestOnlySource(Identity identity) =>
    isTwitterHost(identity.host) ||
    sourceGuestOnly(identity.host) ||
    isBoothHost(identity.host);

bool identityLoginRequired(Identity identity) =>
    isFurAffinityHost(identity.host) ||
    isRule34Host(identity.host) ||
    isFListHost(identity.host) ||
    isSheezyHost(identity.host) ||
    isPawpalzHost(identity.host) ||
    isKomgaIdentity(identity.headers);

IdentitySessionIssue identitySessionIssue(Identity identity) {
  if (identityIsGuestOnlySource(identity)) {
    return IdentitySessionIssue.none;
  }
  final JsonGallerySpec? spec = jsonGallerySpecForHost(identity.host);
  if (spec != null && !spec.needsSignIn) return IdentitySessionIssue.none;
  if (spec == null &&
      isCustomHostGalleryHost(identity.host) &&
      !isCustomHostWebsiteSessionHost(identity.host) &&
      !isEhentaiFamilyHost(identity.host)) {
    // Read-only Custom Host with no session to connect.
    return IdentitySessionIssue.none;
  }
  final String? username = identity.username?.trim();
  if ((username == null || username.isEmpty) &&
      hasCustomHostSession(identity.headers)) {
    return IdentitySessionIssue.none;
  }
  if (username == null || username.isEmpty) {
    // Guest is intentional everywhere except login-only
    // sources, where Anonymous cannot read at all.
    return identityLoginRequired(identity)
        ? IdentitySessionIssue.missing
        : IdentitySessionIssue.none;
  }
  if (isWeasylHost(identity.host) &&
      (hasWeasylSession(identity.headers) ||
          identity.headers?[HttpHeaders.authorizationHeader] != null)) {
    return IdentitySessionIssue.none;
  }
  if (isFanboxHost(identity.host)) return IdentitySessionIssue.none;
  final IdentityStatus status = identityStatus(identity);
  if (status == IdentityStatus.ok) return IdentitySessionIssue.none;
  if (isPhilomenaHost(identity.host) &&
      philomenaApiKey(identity.headers) != null) {
    return IdentitySessionIssue.incomplete;
  }
  return IdentitySessionIssue.missing;
}

String identitySessionIssueMessage(Identity identity) {
  switch (identitySessionIssue(identity)) {
    case IdentitySessionIssue.none:
      return '';
    case IdentitySessionIssue.incomplete:
      return 'Session incomplete: the website session is not '
          'connected, so likes and votes may not sync. '
          'Sign in to reconnect.';
    case IdentitySessionIssue.missing:
      if (identityLoginRequired(identity) &&
          (identity.username?.trim().isEmpty ?? true)) {
        return 'This source needs sign-in; there is no guest mode.';
      }
      return 'No saved session for this account. '
          'Sign in to reconnect.';
  }
}

/// §733: the warning button matches Edit account's
/// session section: Reconnect when something is
/// already saved (incomplete or a stored session to
/// renew), Sign in only when there is nothing.
String identitySessionActionLabel(Identity identity) {
  if (identitySessionIssue(identity) == IdentitySessionIssue.incomplete ||
      hasCustomHostSession(identity.headers) ||
      (identity.headers?[HttpHeaders.authorizationHeader]?.isNotEmpty ??
          false)) {
    return 'Reconnect';
  }
  return 'Sign in';
}
