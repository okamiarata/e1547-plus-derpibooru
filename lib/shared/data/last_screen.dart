/// §468: restore the last screen when the app reopens —
/// unless the previous session ended in an error.
///
/// The last named destination route (section screen) is
/// stored in Settings on every navigation. A session marks
/// itself running at startup and clean when it backgrounds/
/// detaches normally; an uncaught error marks it unclean for
/// the rest of the session, and a native crash never gets to
/// mark it clean at all. Next launch restores the stored
/// route only after a clean end, otherwise it starts Home —
/// never back into the screen that just crashed.
bool lastScreenErrorClose = false;

/// Called by the uncaught-error handler: this session must
/// not be restored, however it ends afterwards.
void markLastScreenErrorClose() {
  lastScreenErrorClose = true;
}

/// The route to open on launch: the stored last screen after
/// a clean close, Home after an error close / crash / first
/// run / a route that no longer exists.
String restoredInitialRoute({
  required bool endedCleanly,
  required String lastRoute,
  required Set<String> routes,
}) {
  if (!endedCleanly) return '/';
  if (lastRoute.isEmpty || !routes.contains(lastRoute)) return '/';
  return lastRoute;
}
