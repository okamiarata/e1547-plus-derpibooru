/// FurryAPI (api.furry.ist) random fursuit photo support.
///
/// FurryAPI is NOT a Gallery source: it has no catalogue, no
/// search, no pagination and no per-photo metadata (no author,
/// date, title, tags or link to the original post). Its one
/// useful endpoint hands out a single random 4K fursuit photo
/// per request:
///
///   GET https://api.furry.ist/furry-img/?format=json&mode=large
///   -> {"url":"https://api.furry.ist/large/00001055.webp",
///       "type":"large","filename":"00001055.webp"}
///
/// `mode=large` is a horizontal photo, `mode=box` a vertical
/// one and `mode=auto` lets the server guess from the device;
/// the app always sends an explicit mode picked from the
/// current orientation. The returned photo URL is stable and
/// immutably cacheable. The catalogue behind the endpoint is
/// deliberately never enumerated: the app only ever asks the
/// API for one random photo at a time.
///
/// The photos are works their creators published on X and the
/// copyright stays with each creator; the API declares no
/// licence and offers no photo-to-creator mapping, so the app
/// shows a generic credit with a link to the creators page
/// ([furryIstThankUrl]) next to every photo. The feature lives
/// inside the Fursuit Database source (the other real-fursuit
/// photos) and nowhere else: no preset, no source of its own.
const String furryIstRandomImageUrl =
    'https://api.furry.ist/furry-img/?format=json';

/// The creators page credited next to every random photo.
const String furryIstThankUrl = 'https://api.furry.ist/thank/';

/// The generic credit shown with every random photo (the API
/// cannot name the photographer of a single photo).
const String furryIstCredit = 'Foto vía FurryAPI';

/// The explicit `mode` for a viewport of [width] x [height]:
/// horizontal photos (`large`) for landscape, vertical photos
/// (`box`) for portrait, so the photo fills the screen instead
/// of letterboxing. Never `auto`: the server-side guess keys
/// off the user agent, not the real orientation.
String furryIstModeForSize(double width, double height) =>
    width >= height ? 'large' : 'box';

/// One random photo as the API returns it: the stable photo
/// [url], its orientation [type] (`large` horizontal, `box`
/// vertical) and the photo [filename]. That is all the
/// metadata there is.
class FurryIstRandomImage {
  const FurryIstRandomImage({
    required this.url,
    required this.type,
    required this.filename,
  });

  final String url;
  final String type;
  final String filename;

  @override
  String toString() => 'FurryIstRandomImage($type, $filename, $url)';
}

/// Parses one FurryAPI JSON answer into a [FurryIstRandomImage].
///
/// Throws a [FormatException] naming the exact problem when
/// the answer is not the documented shape, so the page can
/// show the real failure instead of a generic one.
FurryIstRandomImage parseFurryIstRandomImage(Object? data) {
  if (data is! Map) {
    throw FormatException(
      'FurryAPI returned ${data.runtimeType} instead of a JSON '
      'object: $data',
    );
  }
  final Object? url = data['url'];
  if (url is! String || url.isEmpty) {
    throw FormatException('FurryAPI answer has no photo url: $data');
  }
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
    throw FormatException('FurryAPI photo url is not a URL: $url');
  }
  final Object? type = data['type'];
  if (type is! String || (type != 'large' && type != 'box')) {
    throw FormatException('FurryAPI answer has an unknown photo type: $data');
  }
  final Object? filename = data['filename'];
  if (filename is! String || filename.isEmpty) {
    throw FormatException('FurryAPI answer has no photo filename: $data');
  }
  return FurryIstRandomImage(url: url, type: type, filename: filename);
}
