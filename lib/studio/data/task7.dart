/// Task 7 (Okami 2026-12-12): Creator Requests are manual/link
/// only. This catalog is the commission platforms Okami named
/// plus the commission sections of sources already in the app.
///
/// Nothing here talks to a platform: opening an entry launches
/// the site externally, and tracking a request reuses the
/// existing Requests works (a work with `platform` /
/// `externalUrl`). The app never sends a request, bid, message
/// or payment for the user, and never accepts or delivers work
/// on a platform — those steps stay manual on the site itself.
///
/// Gallery candidates among these (Artist Alley, FurYCH,
/// YCH.art, Commissions.gg, YCH.Commishes, Commiss.io, VGen,
/// FurForge) stay Custom Hosts only: no preset and no
/// recommendation is added for them (verified in
/// `lib/identity/data/presets.dart`). The rest are not Gallery
/// sources at all.
///
/// §204 (Okami 2026-12-12): Etsy, BOOTH, Tailspace, Instagram,
/// Gumroad, ArtStation, DeviantArt, Artconomy, Itaku and Pixiv
/// join the catalog, still manual/link only. BOOTH, DeviantArt
/// and Pixiv are already Gallery sources and Tailspace stays a
/// Custom Host only, so those four sit in Existing sources;
/// the rest are not Gallery sources.
enum CommissionPlatformGroup {
  platforms('Commission platforms'),
  existing('Existing sources');

  const CommissionPlatformGroup(this.label);

  final String label;
}

class CommissionPlatform {
  const CommissionPlatform({
    required this.id,
    required this.name,
    required this.url,
    required this.note,
    this.group = CommissionPlatformGroup.platforms,
    this.galleryCustomHost = false,
  });

  /// Stable id stored on a work (`studio_works_table.platform`).
  final String id;

  final String name;

  /// The site (or section) to open externally.
  final String url;

  /// Honest scope note shown in the hub.
  final String note;

  final CommissionPlatformGroup group;

  /// True when the site can already be added by hand as a
  /// Gallery Custom Host (never a preset/recommendation).
  final bool galleryCustomHost;
}

const String _customHostNote =
    'Manual/link only for requests. Gallery only if you add it '
    'yourself as a Custom Host — no preset, no recommendation. '
    'Bids, messages and payments stay on the site.';

const List<CommissionPlatform> commissionPlatforms = [
  CommissionPlatform(
    id: 'vgen',
    name: 'VGen',
    url: 'https://vgen.co',
    note:
        'Manual/link only for requests; no scraping. Gallery '
        'only if you add it yourself as a Custom Host — no '
        'preset, no recommendation.',
    galleryCustomHost: true,
  ),
  CommissionPlatform(
    id: 'ych-art',
    name: 'YCH.art',
    url: 'https://ych.art',
    note: _customHostNote,
    galleryCustomHost: true,
  ),
  CommissionPlatform(
    id: 'ych-commishes',
    name: 'YCH.Commishes',
    url: 'https://ych.commishes.com',
    note: _customHostNote,
    galleryCustomHost: true,
  ),
  CommissionPlatform(
    id: 'artist-alley',
    name: 'Artist Alley',
    url: 'https://artistalley.org',
    note: _customHostNote,
    galleryCustomHost: true,
  ),
  CommissionPlatform(
    id: 'ko-fi',
    name: 'Ko-fi',
    url: 'https://ko-fi.com',
    note:
        'Manual/link only. Ko-fi payment webhooks need a '
        'receiving backend this app does not have, so payments '
        'are not imported: record them yourself on the request '
        '(price and status).',
  ),
  CommissionPlatform(
    id: 'commissions-gg',
    name: 'Commissions.gg',
    url: 'https://commissions.gg',
    note: _customHostNote,
    galleryCustomHost: true,
  ),
  CommissionPlatform(
    id: 'patreon',
    name: 'Patreon',
    url: 'https://www.patreon.com',
    note:
        'Manual/link only for now. Patreon OAuth would cover '
        'only your own campaign and needs credentials that are '
        'not bundled (no secret in the APK); until that is '
        'configured there is no connect button here.',
  ),
  CommissionPlatform(
    id: 'furforge',
    name: 'FurForge',
    url: 'https://furforge.com',
    note: _customHostNote,
    galleryCustomHost: true,
  ),
  CommissionPlatform(
    id: 'furych',
    name: 'FurYCH',
    url: 'https://furych.com',
    note: _customHostNote,
    galleryCustomHost: true,
  ),
  CommissionPlatform(
    id: 'werewolves-art',
    name: 'werewolves.art',
    url: 'https://werewolves.art',
    note: 'Manual/link only; not a Gallery source.',
  ),
  CommissionPlatform(
    id: 'the-dealers-den',
    name: 'The Dealers Den',
    url: 'https://www.thedealersden.com',
    note:
        'Manual/link only; not a Gallery source. Bids and '
        'payments stay on the site.',
  ),
  CommissionPlatform(
    id: 'behance',
    name: 'Behance',
    url: 'https://www.behance.net',
    note: 'Manual/link only; not a Gallery source.',
  ),
  CommissionPlatform(
    id: 'unvale',
    name: 'Unvale',
    url: 'https://unvale.io',
    note: 'Manual/link only; not a Gallery source.',
  ),
  CommissionPlatform(
    id: 'etsy',
    name: 'Etsy',
    url: 'https://www.etsy.com',
    note:
        'Manual/link only; not a Gallery source. Orders, '
        'messages and payments stay on Etsy.',
  ),
  CommissionPlatform(
    id: 'instagram',
    name: 'Instagram',
    url: 'https://www.instagram.com',
    note:
        'Manual/link only; not a Gallery source. Messages and '
        'any agreement stay on Instagram — track it here with '
        'the profile or post link.',
  ),
  CommissionPlatform(
    id: 'gumroad',
    name: 'Gumroad',
    url: 'https://gumroad.com',
    note:
        'Manual/link only; not a Gallery source. Purchases '
        'and downloads stay on Gumroad.',
  ),
  CommissionPlatform(
    id: 'artstation',
    name: 'ArtStation',
    url: 'https://www.artstation.com',
    note:
        'Manual/link only; not a Gallery source. Messages and '
        'payments stay on ArtStation.',
  ),
  CommissionPlatform(
    id: 'artconomy',
    name: 'Artconomy',
    url: 'https://artconomy.com',
    note:
        'Manual/link only; not a Gallery source. Requests, '
        'messages and payments stay on Artconomy.',
  ),
  CommissionPlatform(
    id: 'itaku',
    name: 'Itaku Commissions',
    url: 'https://itaku.ee/commissions',
    note:
        'Already a Gallery source; commissions/shop tracking '
        'is manual/link only. Messages, bids and payments stay '
        'on Itaku.',
  ),
  CommissionPlatform(
    id: 'picarto-commissions',
    name: 'Picarto Commissions',
    url: 'https://picarto.tv/explore/commissions',
    note:
        'Manual/link only next to BOOTH, itch.io and Itaku '
        'commissions. Kudos, messages and agreements stay on '
        'Picarto; live channels are in Streaming.',
  ),
  CommissionPlatform(
    id: 'picarto-shop',
    name: 'Picarto Shop',
    url: 'https://picarto.tv/explore/shop',
    note:
        'Manual/link only shop tracking next to BOOTH and '
        'itch.io. Purchases stay on Picarto.',
  ),
  CommissionPlatform(
    id: 'picarto-artwork',
    name: 'Picarto Artwork',
    url: 'https://picarto.tv/artwork/recent',
    note:
        'Recent artwork page; Gallery wiring waits for a HAR '
        'of artwork/detail, live channels already read the '
        'official API in Streaming.',
  ),
  CommissionPlatform(
    id: 'booth',
    name: 'BOOTH',
    url: 'https://booth.pm/en',
    note:
        'Already a Gallery source. Shop orders and payments '
        'stay on BOOTH; track the item or shop here with its '
        'link.',
    group: CommissionPlatformGroup.existing,
  ),
  CommissionPlatform(
    id: 'tailspace',
    name: 'Tailspace',
    url: 'https://tailspace.com',
    note: _customHostNote,
    group: CommissionPlatformGroup.existing,
    galleryCustomHost: true,
  ),
  CommissionPlatform(
    id: 'deviantart',
    name: 'DeviantArt',
    url: 'https://www.deviantart.com',
    note:
        'Already a Gallery source. Commission requests, '
        'messages and payments stay on DeviantArt; track the '
        'artist or listing here with its link.',
    group: CommissionPlatformGroup.existing,
  ),
  CommissionPlatform(
    id: 'pixiv',
    name: 'Pixiv',
    url: 'https://www.pixiv.net/en',
    note:
        'Already a Gallery source. Commission requests and '
        'payments stay on Pixiv (see Pixiv Requests below); '
        'track the artist or work here with its link.',
    group: CommissionPlatformGroup.existing,
  ),
  CommissionPlatform(
    id: 'pixiv-requests',
    name: 'Pixiv Requests',
    url: 'https://www.pixiv.net/request/about?lang=en',
    note:
        'Link/manual only: accepting, delivering and payment '
        'happen on Pixiv; track the request here with its '
        'Pixiv link.',
    group: CommissionPlatformGroup.existing,
  ),
  CommissionPlatform(
    id: 'derpibooru-commissions',
    name: 'Derpibooru Commission Directory',
    url: 'https://derpibooru.org',
    note:
        'Link/manual only: open the Commission Directory on '
        'Derpibooru and paste the artist or listing link on '
        'the request.',
    group: CommissionPlatformGroup.existing,
  ),
  CommissionPlatform(
    id: 'furaffinity-commissions',
    name: 'FurAffinity /commissions',
    url: 'https://www.furaffinity.net/commissions/',
    note:
        'Link/manual only: each artist page lives at '
        '/commissions/<username>/ — paste that link on the '
        'request. Nothing is imported or sent for you.',
    group: CommissionPlatformGroup.existing,
  ),
  CommissionPlatform(
    id: 'anthro-art-commissions',
    name: 'anthro.art commission badge',
    url: 'https://anthro.art',
    note:
        'Link/manual only: the commission badge lives on the '
        'artist profile — paste the profile link on the '
        'request.',
    group: CommissionPlatformGroup.existing,
  ),
  CommissionPlatform(
    id: 'fursuit-builders',
    name: 'Fursuit builders (getfursu.it)',
    url: 'https://getfursu.it/',
    note:
        'Link/manual only: browse builders in the getfursu.it '
        'creator directory (already a Feeds wiki) and contact '
        'them manually; track the request here.',
    group: CommissionPlatformGroup.existing,
  ),
];

CommissionPlatform? commissionPlatformById(String? id) {
  if (id == null || id.isEmpty) return null;
  for (final CommissionPlatform platform in commissionPlatforms) {
    if (platform.id == id) return platform;
  }
  return null;
}

/// Display label for a stored platform id; an unknown id (typed
/// or from a newer catalog) shows as itself, never blank.
String commissionPlatformLabel(String? id) =>
    commissionPlatformById(id)?.name ??
    // §1219: retired platforms keep their label on works
    // already tracked; only the catalog entry is gone.
    const {'commiss-io': 'Commiss.io'}[id] ??
    (id ?? '');

/// A manual external link is valid when empty (no link yet) or
/// an http(s) URL with a host. Anything else is refused in the
/// editor instead of being stored as a broken open action.
bool isValidExternalWorkUrl(String url) {
  final String trimmed = url.trim();
  if (trimmed.isEmpty) return true;
  final Uri? uri = Uri.tryParse(trimmed);
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
}
