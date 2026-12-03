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

/// The setup state of [identity], from its stored headers only.
IdentityStatus identityStatus(Identity identity) {
  if (isTwitterHost(identity.host)) {
    // Twitter is guest-only: there is no sign-in, so a guest
    // identity is fully set up.
    return IdentityStatus.ok;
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
