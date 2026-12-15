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

/// Gallery Favourites capture: source errors reach the user as honest text, never
/// as a raw Dart exception ("Unsupported operation: …" on
/// the ExHentai Gallery Favourites card, Okami 2026-12-14).
/// Strips exception-type prefixes; the message itself stays.
String friendlySourceError(String message) {
  String text = message.trim();
  text = text.replaceFirst(
    RegExp(
      r'^(Unsupported operation|UnsupportedError|Bad state|Exception):\s*',
    ),
    '',
  );
  text = text.replaceFirst(RegExp(r'^[A-Za-z]+Exception:\s*'), '');
  return text.isEmpty ? message : text;
}
