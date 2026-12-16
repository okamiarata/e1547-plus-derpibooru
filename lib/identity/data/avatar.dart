import 'package:e1547/identity/data/identity.dart';
import 'package:e1547/identity/data/status.dart';
import 'package:e1547/shared/shared.dart';

/// §361: internal per-identity timestamp of the last own
/// profile-image refresh. Stored with the identity config,
/// stripped before any request, and used only so Accounts
/// paints the persisted avatar instantly instead of asking
/// every source again on every open.
const String identityAvatarCheckedAtHeader = 'x-fluffyhoof-avatar-checked-at';

/// A persisted account avatar is refreshed in the background
/// at most monthly (or immediately when missing, after a
/// session is saved, or by hand from Accounts).
const Duration identityAvatarRefreshAge = Duration(days: 30);

enum IdentityAvatarKind {
  /// Real profile image persisted for this account/source.
  image,

  /// Guest / Anonymous: eared placeholder, no question mark.
  guest,

  /// A named account whose web session is not saved yet, or
  /// whose source has not yielded a profile image: eared
  /// placeholder with a question mark beside it.
  signedInMissing,
}

enum IdentityAvatarEars { dog, cat, wolf }

bool identityIsGuest(Identity identity) =>
    identity.username == null || identity.username!.trim().isEmpty;

/// Guest is never confused with a named account missing its
/// session/avatar: only the latter gets the question mark.
IdentityAvatarKind identityAvatarKind(
  Identity identity, {
  required String? avatarUrl,
}) {
  if (avatarUrl != null && avatarUrl.trim().isNotEmpty) {
    return IdentityAvatarKind.image;
  }
  return identityIsGuest(identity)
      ? IdentityAvatarKind.guest
      : IdentityAvatarKind.signedInMissing;
}

/// Stable placeholder variant per account/source: floppy dog
/// ears, cat ears, or longer wolf ears.
IdentityAvatarEars identityAvatarEars(Identity identity) {
  final String seed = '${identity.host}|${identity.username ?? ''}';
  int hash = 0;
  for (final int unit in seed.codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  return IdentityAvatarEars.values[hash % IdentityAvatarEars.values.length];
}

DateTime? identityAvatarCheckedAt(Identity identity) =>
    DateTime.tryParse(identity.headers?[identityAvatarCheckedAtHeader] ?? '');

/// Whether opening Accounts/selector should refresh this
/// account's persisted avatar in the background. Guests never
/// refresh; a named account refreshes when its avatar is
/// missing and never checked (or the last check is stale),
/// when the stored avatar is older than
/// [identityAvatarRefreshAge], or when forced (session saved /
/// manual refresh). A named account without a complete
/// session still gets one check — public profiles (DeviantArt,
/// Bluesky, Pixiv…) carry the avatar — then the timestamp
/// keeps it from retrying on every open.
bool identityAvatarNeedsRefresh(
  Identity identity, {
  required String? avatarUrl,
  DateTime? now,
  bool force = false,
}) {
  if (identityIsGuest(identity)) return false;
  if (force) return true;
  final DateTime? checked = identityAvatarCheckedAt(identity);
  if (checked == null) return true;
  final DateTime at = now ?? DateTime.now();
  if (at.difference(checked) >= identityAvatarRefreshAge) return true;
  // Missing avatar + incomplete session: the question-mark
  // placeholder stands until the session is saved (which
  // forces a refresh) or the monthly check comes due.
  if ((avatarUrl == null || avatarUrl.trim().isEmpty) &&
      identityStatus(identity) != IdentityStatus.ok) {
    return false;
  }
  return false;
}

/// §361: a Dev Tools source (user-imported JSON spec) gets a
/// DEV label beside its host URL and a DEV badge on its
/// account avatar in Accounts and the selectors.
bool identityIsDevToolsSource(Identity identity) =>
    jsonGallerySpecForHost(identity.host) != null;

/// §361 source-kind label/badge: DEV for a Dev Tools source,
/// CUSTOM for a Custom Host, never both — when a Dev Tools
/// spec also resolves as a Custom Host, DEV wins alone.
enum IdentitySourceKind { dev, custom }

IdentitySourceKind? identitySourceKind(Identity identity) {
  if (identityIsDevToolsSource(identity)) return IdentitySourceKind.dev;
  // §482: Sheezy.Art is a preset reusing the HTML adapter
  // registry; it never wears the CUSTOM label.
  if ((isCustomHostGalleryHost(identity.host) &&
          !isSheezyHost(identity.host)) ||
      isTailspaceHost(identity.host)) {
    return IdentitySourceKind.custom;
  }
  return null;
}

extension IdentitySourceKindLabel on IdentitySourceKind {
  String get label => switch (this) {
    IdentitySourceKind.dev => 'DEV',
    IdentitySourceKind.custom => 'CUSTOM',
  };
}

/// §361: a session/account save invalidates the avatar
/// check stamp (next Accounts open refreshes once), while
/// stamping the check itself does not.
bool identityAvatarInvalidated(Identity before, Identity after) {
  if (before.host != after.host || before.username != after.username) {
    return true;
  }
  Map<String, String> clean(Map<String, String>? headers) => {
    for (final MapEntry<String, String> e
        in (headers ?? const <String, String>{}).entries)
      if (e.key != identityAvatarCheckedAtHeader) e.key: e.value,
  };
  final Map<String, String> a = clean(before.headers);
  final Map<String, String> b = clean(after.headers);
  if (a.length != b.length) return true;
  for (final MapEntry<String, String> e in a.entries) {
    if (b[e.key] != e.value) return true;
  }
  return false;
}

Identity identityWithoutAvatarCheck(Identity identity) {
  if (identity.headers == null ||
      !identity.headers!.containsKey(identityAvatarCheckedAtHeader)) {
    return identity;
  }
  final Map<String, String> headers = Map.of(identity.headers!)
    ..remove(identityAvatarCheckedAtHeader);
  return identity.copyWith(headers: headers);
}
