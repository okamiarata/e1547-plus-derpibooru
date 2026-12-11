import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';

/// A site the app knows how to talk to, offered as a preset when
/// adding a source instead of typing a host URL by hand.
///
/// Picking a preset fills the host field, so the form knows from the
/// start whether the site needs an API key and a website session —
/// no going back to edit the source afterwards.
class SourcePreset {
  const SourcePreset({required this.name, required this.host});

  /// Display name in the picker.
  final String name;

  /// The site's host URL.
  final String host;

  /// Whether the site speaks the Philomena API (Derpibooru, Tantabus
  /// and the other boorus) instead of the e621/Danbooru API.
  bool get isPhilomena => isPhilomenaHost(host);

  /// Whether the site is FurAffinity (HTML scraping, no API — the
  /// login is the `a` + `b` website session cookies).
  bool get isFurAffinity => isFurAffinityHost(host);

  /// Whether the site is Twitter / X. No Twitter preset is offered
  /// for now (see [sourcePresets]); this stays for identities and
  /// links the user already has.
  bool get isTwitter => isTwitterHost(host);

  /// Whether the site is DeviantArt (guest RSS gallery/search
  /// plus oEmbed detail, optional OAuth sign-in for galleries,
  /// collections, favourites, the watched feed and upload).
  bool get isDeviantArt => isDeviantArtHost(host);

  /// Whether the site is the Yerf Historical Archive (read-only,
  /// guest-only: static HTML artist galleries — no account at
  /// all, no sign-in).
  bool get isYerf => isYerfHost(host);

  /// Whether the site is Bluesky (AT Protocol: guest public
  /// reads, optional app-password sign-in for search and likes).
  bool get isBluesky => isBlueskyHost(host);

  /// Whether the site is Pixiv (website ajax JSON: guest public
  /// works, optional WebView sign-in for R18/bookmarks).
  bool get isPixiv => isPixivHost(host);

  /// Pixiv R-18 only variant: same site/session, R-18 home
  /// and categories. Offered only while NSFW is on.
  bool get isPixivR18 => isPixivR18Host(host);

  /// Whether the site is Reddit (old.reddit.com JSON: guest
  /// reads, optional WebView sign-in when Reddit walls off
  /// guest JSON; read-only either way).
  bool get isReddit => isRedditHost(host);

  /// Whether the site is anthro.art (read-only, guest-only:
  /// embedded-JSON list/detail pages — no account, no sign-in,
  /// no API key; guests only receive Everyone+Teen posts).
  bool get isAnthroArt => isAnthroArtHost(host);

  /// Whether the site is db.fursuit.me (read-only, guest-only:
  /// fursuit database browse/search/detail HTML — no account,
  /// no sign-in, no API key; everything is safe).
  bool get isFursuitDb => isFursuitDbHost(host);

  /// Tailspace compatibility for a manually added Custom Host.
  /// Deliberately has no preset entry below.
  bool get isTailspace => isTailspaceHost(host);

  /// FurPic compatibility for a manually added Custom Host.
  /// Deliberately has no preset entry below.
  bool get isFurPic => isFurPicHost(host);

  /// Custom Host gallery compatibility (Artist Alley, FurYCH,
  /// YCH.art, Commissions.gg, YCH.Commishes, Commiss.io, VGen,
  /// FurForge, FurTrack). Deliberately no preset entries below.
  bool get isCustomHostGallery => isCustomHostGalleryHost(host);

  /// Whether the site is WildDream Art (HTML art
  /// index/search/galleries/favorites/details, all-ages;
  /// guest complete, optional website session for favorites;
  /// guest reads fall back from www to the static mirror).
  bool get isWildDream => isWildDreamHost(host);

  /// Whether the site is SoFurry (official preset:
  /// browse/search/author/likes/folder/detail JSON, optional
  /// PAT or OAuth PKCE sign-in).
  bool get isSoFurry => isSoFurryHost(host);

  /// Whether the site is F-List (Characters search/feeds/
  /// import plus Gallery image search; optional website
  /// session, no API key).
  bool get isFList => isFListHost(host);

  /// Whether the site is BOOTH (read-only, guest-only shop
  /// listings/search/detail; no account, no sign-in).
  bool get isBooth => isBoothHost(host);
}

/// The sites offered in the picker, in picker order.
///
/// Ponybooru and Twitter / X deliberately have no preset
/// (2026-12-07): Ponybooru fails and Derpibooru covers that place,
/// and Twitter through Nitter is paused — a future Twitter source
/// would use the official API or twitterapi.io, which need paid
/// credits this unfunded project does not buy for now, so Bluesky
/// below is the offered alternative. The Twitter/Nitter code and
/// research stay in the app, and an identity the user already has
/// for either site keeps working; removing a preset deletes no
/// user data.
const List<SourcePreset> sourcePresets = [
  SourcePreset(name: 'e621', host: 'https://e621.net'),
  SourcePreset(name: 'e926', host: 'https://e926.net'),
  SourcePreset(name: 'Derpibooru', host: 'https://derpibooru.org'),
  SourcePreset(name: 'Tantabus', host: 'https://tantabus.ai'),
  SourcePreset(name: 'Furbooru', host: 'https://furbooru.org'),
  // Danbooru family, not Philomena: blep.art answers the e621 v2
  // API exactly like e621, so no adapter is needed and
  // isPhilomena is false for it automatically.
  SourcePreset(name: 'blep.art', host: 'https://blep.art'),
  // FurAffinity has no API at all: the adapter scrapes the site's
  // HTML with the `a` + `b` website session cookies, so
  // isFurAffinity is true for it and isPhilomena false.
  SourcePreset(name: 'FurAffinity', host: 'https://furaffinity.net'),
  // DeviantArt: guest galleries and text search go through the
  // public RSS backend (backend.deviantart.com) and the detail
  // page through oEmbed; the optional sign-in is official OAuth
  // (public client + PKCE, no secret) unlocking galleries,
  // collections/favourites, the watched feed, fave and — with
  // the extra stash scope — upload. See DEVIANTART.md.
  SourcePreset(name: 'DeviantArt', host: 'https://deviantart.com'),
  // Yerf is a frozen historical archive (1996–2004), read-only
  // and guest-only: static HTML artist galleries, no search, no
  // account at all — so isYerf is true for it and there is no
  // sign-in.
  SourcePreset(name: 'Yerf Archive', host: 'https://yerf.metafur.org'),
  // Bluesky speaks the AT Protocol: guest reads go through the
  // public AppView, and the optional sign-in is an app password
  // (never the main password) that unlocks hashtag/text search,
  // the timeline and likes. See BLUESKY.md.
  SourcePreset(name: 'Bluesky', host: 'https://bsky.app'),
  // Pixiv has no official reader API: the adapter uses the
  // website's ajax JSON. Guest reads public works; the optional
  // sign-in is a website session (PHPSESSID from a WebView)
  // unlocking R18 and bookmarks. See PIXIV.md.
  SourcePreset(name: 'Pixiv', host: 'https://www.pixiv.net'),
  // Pixiv R-18 only: a second source sharing the Pixiv
  // website session (never a second login), with the R-18
  // home/categories. Hidden while NSFW is off.
  SourcePreset(name: 'Pixiv R-18', host: pixivR18Host),
  // Reddit Gallery temporarily discarded 2026-12-08 (black
  // tiles on device, r/furry): no preset/recommendation,
  // existing identities and data are kept, and the Feeds
  // RSS route stays. See REDDIT.md.
  // anthro.art is read-only and guest-only: list/detail data is
  // embedded JSON in the HTML, NSFW tiers are excluded
  // server-side for guests, and there is no sign-in. See
  // ANTHRO_ART.md.
  SourcePreset(name: 'anthro.art', host: 'https://anthro.art'),
  // Fursuit Database temporarily discarded 2026-12-07 (HTTP
  // 403 on device): no preset/recommendation, existing
  // identities and data are kept.
  // WildDream Art: the art index, keyword/tag search, artist
  // galleries, favorites and artwork details are plain HTML
  // and the site is all-ages. Guest is complete; the
  // optional sign-in is a website session (no API key)
  // unlocking favorites. Guest reads try www first and fall
  // back to the static.zjuapa.com mirror (www walls some
  // networks); the session only ever travels to www. See
  // WILDDREAM.md.
  SourcePreset(name: 'WildDream Art', host: 'https://www.wilddream.net'),
  // SoFurry is an official preset: reads use the site's JSON
  // (global browse/search home, author gallery, likes,
  // folders, submission detail incl. Writing), and sign-in is
  // the user's own Personal Access Token or OAuth PKCE
  // (public app id, no secret embedded), sent first on
  // detail/browse. See SOFURRY.md.
  SourcePreset(name: 'SoFurry', host: 'https://sofurry.com'),
  // F-List: Characters search/feeds/import and Gallery image
  // search over character profiles; optional website session.
  SourcePreset(name: 'F-List', host: 'https://www.f-list.net'),
  // BOOTH is a Gallery source (Okami 2026-12-11), read-only
  // and guest-only: item listing/search, creator shops and
  // item detail as grid posts, price in yen, buying manual
  // on BOOTH. FANBOX creators sell their Shop items here.
  SourcePreset(name: 'BOOTH', host: 'https://booth.pm'),
];

/// The preset for [host] (a full URL or a bare hostname), or `null`
/// when the host is not one of the known sites.
SourcePreset? sourcePresetForHost(String host) {
  final String normalized;
  try {
    normalized = normalizeHostUrl(host);
  } on FormatException {
    return null;
  }
  for (final SourcePreset preset in sourcePresets) {
    if (normalizeHostUrl(preset.host) == normalized) return preset;
  }
  return null;
}

/// AI sources hidden when the global AI switch is off.
bool isAiSourceHost(String host) {
  final String h = host.toLowerCase();
  return h.contains('blep.art') || h.contains('tantabus.ai');
}

/// AI tag blacklist applied when the global AI switch is off.
const List<String> aiTagBlacklist = [
  'ai_generated',
  'ai-generated',
  'ai_art',
  'ai-art',
  'generated_by_ai',
  'ai',
];

bool hasAiTag(Iterable<String> tags) {
  final Set<String> normalized = tags
      .map((t) => t.toLowerCase().trim().replaceAll(' ', '_'))
      .toSet();
  return aiTagBlacklist.any(normalized.contains);
}

/// Custom Host-only sources (never presets): detected sign-in
/// method shown when the user types/pastes the host or link.
const Map<String, String> customHostSignInMethods = {
  'tailspace.com': 'Website session (optional)',
  'furpic.net': 'Guest (no sign-in)',
  'artistalley.org': 'Website session (optional)',
  'furych.com': 'Website session (optional)',
  'ych.art': 'Website session (optional)',
  'commissions.gg': 'Website session (optional)',
  'ych.commishes.com': 'Website session (optional)',
  'commiss.io': 'Website session (optional)',
  'vgen.co': 'Website session (optional)',
  'furforge.com': 'Website session (optional)',
  'furtrack.com': 'Website session (optional)',
};

String? customHostSignInMethod(String input) {
  String name = input.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) name = uri.host;
  name = name.split('/').first;
  if (name.startsWith('www.')) name = name.substring(4);
  return customHostSignInMethods[name];
}

bool isCustomHostOnlySource(String input) =>
    customHostSignInMethod(input) != null;
