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
