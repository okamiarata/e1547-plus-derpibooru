/// §236/§395: whether a source error is asking the user
/// to sign in again, so its error surface offers a Sign in
/// button for that source instead of only Retry.
bool sessionErrorNeedsSignIn(String message) {
  final String lower = message.toLowerCase();
  return lower.contains('session expired') ||
      lower.contains('sign in again') ||
      lower.contains('sign-in again') ||
      lower.contains('not signed in') ||
      lower.contains('log in again') ||
      lower.contains('login required') ||
      lower.contains('sign in to') ||
      lower.contains('need sign-in') ||
      lower.contains('needs sign-in') ||
      lower.contains('need sign in') ||
      lower.contains('needs sign in') ||
      lower.contains('please sign in') ||
      lower.contains('reconnect in edit account') ||
      lower.contains('sign in / reconnect') ||
      // Gallery Favourites capture: FurAffinity/BOOTH/F-List/Tailspace phrase it as a
      // website-session problem ("needs a website session",
      // "connect/reconnect the BOOTH website session") — those
      // error cards showed no Sign in button (Okami capture,
      // 2026-12-14).
      lower.contains('website session') ||
      // §1134 PawPalz PC: its honest error is Spanish
      // («Reconecta la sesión web en Editar cuenta»),
      // so §1132 auto-open/Sign in never fired.
      lower.contains('reconecta la sesión') ||
      lower.contains('reconecta la sesion') ||
      lower.contains('sesión web') ||
      lower.contains('sesion web') ||
      lower.contains('requires signing in') ||
      lower.contains('sign in on the website') ||
      lower.contains('connect the') && lower.contains('session');
}

/// §677: whether a source error is a wrong server
/// address (own-server 404), so its error surface offers
/// Edit account for that source instead of only Retry.
bool sessionErrorNeedsEditAccount(String message) =>
    message.toLowerCase().contains('edit account');

/// Gallery Favourites capture: source errors reach the user as honest text, never
/// as a raw Dart exception ("Unsupported operation: …" on
/// the ExHentai Gallery Favourites card, Okami 2026-12-14).
/// Strips exception-type prefixes; the message itself stays.
String friendlySourceError(String message) {
  String text = message.trim();
  // §676: an expired/invalid token (Twitch 401, Okami
  // tablet) is a sign-in problem, not a raw DioException
  // dump with validateStatus boilerplate.
  final String lower = text.toLowerCase();
  // §1144: an already-readable source error naming its
  // hosts and the reconnect fix (WildDream PC 403) must
  // survive verbatim — rewriting it as a bare refused
  // sign-in hid that guest/mirror also walled and that
  // the saved session was kept.
  // §1242: MyGallery Spanish wall error («comprobación
  // de Cloudflare (HTTP 403)… reconecta la sesión web»)
  // was rewritten as generic refused sign-in.
  if (lower.contains('sesión web') && lower.contains('reconecta')) {
    return text.replaceFirst(RegExp(r'^[A-Za-z]+Exception:\s*'), '');
  }
  if ((lower.contains('did not answer') ||
          // §1145: BOOTH's readable 403 («needs your
          // sign-in… saved website session was not
          // deleted; reconnect it, its own link in Edit
          // account») was rewritten as the generic
          // refused sign-in, hiding the own-link fix.
          lower.contains('website session')) &&
      (lower.contains('reconnect') || lower.contains('website session'))) {
    return text.replaceFirst(RegExp(r'^[A-Za-z]+Exception:\s*'), '');
  }
  if (lower.contains('status code of 401') ||
      lower.contains('http 401') ||
      lower.contains('401 unauthorized')) {
    return 'Sign-in expired or the token is not valid. '
        'Please sign in again inside FluffyHoofs.';
  }
  if (lower.contains('status code of 403') ||
      lower.contains('http 403') ||
      lower.contains('403 forbidden')) {
    return 'The source refused this sign-in (403). '
        'Please sign in again inside FluffyHoofs.';
  }
  // §677: a 404 from an own server (Nextcloud tablet)
  // is a wrong address, not a connection failure.
  if (lower.contains('status code of 404') ||
      lower.contains('http 404') ||
      lower.contains('404 not found')) {
    return 'The server answered 404 at this address. '
        'Check the server URL in Edit account.';
  }
  // §700: a timed-out source says so, with Retry —
  // never an endless loading hexagon.
  if (lower.contains('timeout') || lower.contains('timed out')) {
    return 'The source took too long to answer. '
        'Check the connection and tap Retry.';
  }
  if (lower.contains('dioexception')) {
    return 'The source could not be reached. Check the '
        'connection and try again.';
  }
  text = text.replaceFirst(
    RegExp(
      r'^(Unsupported operation|UnsupportedError|Bad state|Exception):\s*',
    ),
    '',
  );
  text = text.replaceFirst(RegExp(r'^[A-Za-z]+Exception:\s*'), '');
  return text.isEmpty ? message : text;
}

/// §1132: on PC, a load that fails because a website
/// session is required opens that session capture by
/// itself (Okami 2026-12-28 11:13 CST: FurAffinity
/// Gallery only showed «Failed to load posts»). Pure
/// gate so the rule is testable: desktop only, the
/// error really asks for sign-in, and this exact
/// source+error has not already auto-opened (no loop
/// when the user cancels or the session still fails;
/// the manual Sign in button stays).
bool autoWebSessionShouldOpen({
  required bool isDesktop,
  required String errorText,
  required bool alreadyOpened,
}) => isDesktop && !alreadyOpened && sessionErrorNeedsSignIn(errorText);

/// §1132: identity of one auto-open, so two tabs or
/// panels failing on the same source open one capture,
/// never a stack of them.
String autoWebSessionKey({
  required String host,
  required String? username,
  required String errorText,
}) => '$host|${username ?? ''}|${errorText.hashCode}';
