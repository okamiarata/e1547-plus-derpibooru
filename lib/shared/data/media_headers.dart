/// HTTP headers a media URL needs before its CDN will serve it.
///
/// Fandom's `static.wikia.nocookie.net`, Pixiv's
/// `i.pximg.net` and FurAffinity's `t.`/`d.`/`a.` CDN hosts
/// reject or throttle hotlinks without a Referer. The article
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
  } else if (host == 't.furaffinity.net' ||
      host == 'd.furaffinity.net' ||
      host == 'a.furaffinity.net') {
    // Grid thumbs (`t.`), full files (`d.`) and avatars (`a.`)
    // are only ever hotlinked from furaffinity.net pages in a
    // browser; bare app requests with no Referer are the ones
    // the CDN answers with 403/429 under a grid burst, which
    // left black tiles until the post was opened (the detail
    // preview is a different `@600` URL that had not failed).
    fallback = 'https://www.furaffinity.net/';
  } else if (host == 'preview.redd.it' ||
      host == 'i.redd.it' ||
      host == 'external-preview.redd.it' ||
      host.endsWith('.redditmedia.com')) {
    // Reddit media CDNs stall or 403 bare app requests in a
    // grid burst (black tiles waiting forever on device).
    fallback = 'https://www.reddit.com/';
  }
  if (fallback == null) return null;
  final String value = referer != null && referer.trim().isNotEmpty
      ? referer.trim()
      : fallback;
  return {
    'Referer': value,
    if (fallback == 'https://www.reddit.com/')
      'User-Agent':
          'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
          '(KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36',
  };
}

/// The Referer value for [url], or null when none is required.
String? mediaRefererForUrl(String url, {String? referer}) =>
    mediaHttpHeaders(url, referer: referer)?['Referer'];
