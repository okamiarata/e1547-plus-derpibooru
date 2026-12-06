/// HTTP headers a media URL needs before its CDN will serve it.
///
/// Fandom's `static.wikia.nocookie.net` and Pixiv's
/// `i.pximg.net` reject hotlinks without a Referer. The article
/// URL is the best referer when the caller knows it; otherwise
/// the owning site's origin is enough for the CDN check. Other
/// hosts get no invented headers.
Map<String, String>? mediaHttpHeaders(String url, {String? referer}) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return null;
  final String host = uri.host.toLowerCase();
  String? fallback;
  if (host == 'static.wikia.nocookie.net' ||
      host.endsWith('.wikia.nocookie.net')) {
    fallback = 'https://www.fandom.com/';
  } else if (host == 'i.pximg.net' || host.endsWith('.pximg.net')) {
    fallback = 'https://www.pixiv.net/';
  }
  if (fallback == null) return null;
  final String value = referer != null && referer.trim().isNotEmpty
      ? referer.trim()
      : fallback;
  return {'Referer': value};
}

/// The Referer value for [url], or null when none is required.
String? mediaRefererForUrl(String url, {String? referer}) =>
    mediaHttpHeaders(url, referer: referer)?['Referer'];
