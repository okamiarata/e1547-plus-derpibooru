/// Canonical watch-page URL for an external video embed.
///
/// Embed URLs (`youtube-nocookie.com/embed/<id>`,
/// `player.vimeo.com/video/<id>`) are meant to live inside an
/// iframe on another page. Opening one directly in the browser
/// fails — YouTube answers Error 153 (player configuration)
/// because the embed has no embedding page/referrer (phone
/// evidence 2026-12-09, FurAffinity embedded video). Anything
/// the user opens externally must therefore go to the normal
/// watch page instead. Non-embed URLs pass through unchanged.
String canonicalExternalVideoUrl(String url) {
  final String trimmed = url.trim();
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri == null || uri.host.isEmpty) return trimmed;
  final String host = uri.host.toLowerCase();
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();

  const Set<String> youTubeHosts = {
    'youtube.com',
    'www.youtube.com',
    'm.youtube.com',
    'music.youtube.com',
    'youtube-nocookie.com',
    'www.youtube-nocookie.com',
  };
  if (youTubeHosts.contains(host) &&
      segments.length >= 2 &&
      const {'embed', 'shorts', 'live', 'v'}.contains(segments[0])) {
    final Map<String, String> query = {'v': segments[1]};
    // Embeds carry the start offset as `start=<seconds>`;
    // watch pages take `t=<seconds>s`.
    final String? start =
        uri.queryParameters['start'] ?? uri.queryParameters['t'];
    if (start != null && start.isNotEmpty) {
      query['t'] = RegExp(r'^\d+$').hasMatch(start) ? '${start}s' : start;
    }
    return Uri.https('www.youtube.com', '/watch', query).toString();
  }

  const Set<String> vimeoHosts = {
    'vimeo.com',
    'www.vimeo.com',
    'player.vimeo.com',
  };
  if (vimeoHosts.contains(host) &&
      segments.length >= 2 &&
      segments[0] == 'video' &&
      int.tryParse(segments[1]) != null) {
    // A private-video hash travels as `?h=` on the player URL
    // and as a path segment on the watch page.
    final String? hash = uri.queryParameters['h'];
    final String path =
        '/${segments[1]}${hash != null && hash.isNotEmpty ? '/$hash' : ''}';
    final Uri watch = Uri.https('vimeo.com', path);
    return uri.fragment.isEmpty
        ? watch.toString()
        : watch.replace(fragment: uri.fragment).toString();
  }

  return trimmed;
}
