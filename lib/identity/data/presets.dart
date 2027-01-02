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

  /// Whether the site is Yerf VCL (vcl.yerf.org img-booru,
  /// §678: documented read-only API, guest reads plus an
  /// optional own API key for a higher quota; no writes).
  bool get isYerfVcl => isYerfVclHost(host);

  /// Whether the site is Pawchive (§689: Kemono-based
  /// creator archive, guest API reads plus an optional
  /// website session for favorites; read-only, NSFW).
  bool get isPawchive => isPawchiveHost(host);

  /// Whether the site is IWIFTP (§679: iwiftp.yerf.org
  /// copyparty file archive — guest read-only test source
  /// for WebDAV-style browsing; no account, no API key).
  bool get isIwiftp => isIwiftpHost(host);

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

  /// Whether the site is Inkbunny (official API, read-only:
  /// guest, or own username + API key — never the account
  /// password).
  bool get isInkbunny => isInkbunnyHost(host);

  /// Rule34 (Kurosearch): tag search over rule34.xxx with
  /// the user's own api_key/user_id, read-only.
  bool get isRule34 => isRule34Host(host);

  /// Whether the site is Weasyl (official API: guest frontpage
  /// and artist galleries, optional own API key for ratings
  /// and favorites; web search enriched via API §257).
  bool get isWeasyl => isWeasylHost(host);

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

  /// E-Hentai / ExHentai compatibility for a manually added
  /// Custom Host (§213). Deliberately no preset entries.
  bool get isEhentai => isEhentaiFamilyHost(host);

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

  /// Whether the site is itch.io (§440, read-only, guest-only
  /// shop listings/search/detail; no sign-in).
  bool get isItch => isItchHost(host);

  /// Whether the site is Sheezy.Art (§482 preset: guest
  /// browse/search/artist/detail HTML, optional website
  /// session; no official reader API, read-only).
  bool get isSheezy => isSheezyHost(host);

  /// Whether the site is Tumblr (§646 base source: blog
  /// RSS in Feeds, Submit prepared; posting needs the
  /// user's own registered Tumblr app, never embedded).
  bool get isTumblr => isTumblrHost(host);

  /// Whether the site is Newgrounds (§646 Submit
  /// prepared; Gallery Movies/Video planned, RSS in
  /// Feeds already).
  bool get isNewgrounds => isNewgroundsHost(host);

  /// PawPalz (§647): 18+ furry social, manual website
  /// session; feed/post prepared, HAR wires it.
  bool get isPawpalz => isPawpalzHost(host);

  /// MangaDex (§661): General manga source over the public
  /// guest API; manga pools with selectable chapter
  /// language, scanlator credit, read-only.
  bool get isMangaDex => isMangaDexHost(host);

  /// Hanime (§669): NSFW source — Gallery images
  /// (browse/images, channels as tags) plus Streaming
  /// video. Hidden silently while NSFW is off.
  bool get isHanime => isHanimeHost(host);

  /// ToonKotsu (§694): General manga source, guest
  /// reads plus optional website session; manga pools
  /// with chapters/pages like MangaDex, read-only.
  bool get isToonkotsu => isToonkotsuHost(host);

  /// VerComicsPorno (§993): adult comics in Spanish,
  /// Manga/Series only, guest reads plus optional
  /// website session, NSFW always, read-only.
  bool get isVerComicsPorno => isVerComicsPornoHost(host);

  /// VerMangaPorno (§1007): adult manga/doujinshi in
  /// Spanish, Manga/Series only, guest reads plus
  /// optional website session, NSFW always, read-only.
  bool get isVerMangaPorno => isVerMangaPornoHost(host);

  /// HentaiDB (§996): new-domain adult host, guest
  /// only — Manga reading face here, Streaming video
  /// face in Streaming, never mixed, no password,
  /// account or website session, NSFW always.
  bool get isHentaiDb => isHentaiDbHost(host);

  /// Hanimu (§1097): adult manga/doujinshi archive,
  /// Manga/Series face here (Streaming video face is
  /// its own preset/round, never mixed), guest API
  /// reads plus optional website session, NSFW
  /// always, no manga favourite/like (Bookmarks).
  bool get isHanimu => isHanimuHost(host);

  /// nhentai (§994): adult doujinshi/manga archive,
  /// Manga/Series only, guest API v2 reads plus
  /// optional website session, NSFW always, read-only.
  bool get isNhentai => isNhentaiHost(host);

  /// TMOHentai (§997): doujinshi hentai en español,
  /// Manga/Series only, guest reads plus optional
  /// website session, NSFW always, read-only.
  bool get isTmoHentai => isTmoHentaiHost(host);

  /// BatCave (§1011): western comics, Manga/Series
  /// only, guest reads plus optional website
  /// session, mixed rating, read-only.
  bool get isBatCave => isBatCaveHost(host);

  /// Comix (§995): manga/manhwa/manhua reader,
  /// Manga/Series only, guest reads plus optional
  /// website session for the library, read-only.
  bool get isComix => isComixHost(host);

  /// MyHentaiGallery/MyMangaGallery (§1008): adult
  /// comic/manga archives, Manga/Series only, guest
  /// reads plus optional website session (favourite
  /// heart syncs), NSFW always.
  bool get isMyGallery => isMyGalleryHost(host);

  /// Nyiff (§1188): furry NSFW comic reader,
  /// Manga/Series only, guest-only (no sign-in or
  /// favourite on the site), NSFW always, read-only.
  bool get isNyiff => isNyiffHost(host);

  /// LionWebsite (§1280): furry NSFW comics,
  /// Manga/Series only, guest-only (no sign-in or
  /// favourite proven by HAR), NSFW always.
  bool get isLionWebsite => isLionWebsiteHost(host);

  /// Yiff Party (§1280): furry NSFW image board,
  /// Gallery only, guest-only (no sign-in or
  /// account favourite proven by HAR), NSFW always.
  bool get isYiffParty => isYiffPartyHost(host);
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
  // Yerf VCL (§678/§680, Okami): the vcl.yerf.org
  // img-booru — a different site from the frozen archive
  // above. It has login: embedded sign-in opens Account,
  // API Keys to create the optional own API key
  // (permission-gated, validated at save, higher quota,
  // fav:<username> favourites readable). Guest reads
  // stay. The API only reads — no like/fav/follow writes,
  // out of Submit.
  SourcePreset(name: 'Yerf VCL', host: 'https://vcl.yerf.org'),
  // IWIFTP (§679, Okami): public copyparty file archive,
  // guest read-only; Gallery images/video via its ~search
  // API and folder listings, Multimedia/Fiction read the
  // same archive. Adult archive: NSFW-classified, hidden
  // while NSFW is off, out of Submit.
  SourcePreset(name: 'IWIFTP (Yerf files)', host: 'https://iwiftp.yerf.org'),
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
  // Inkbunny official API (§209 guest, §758 username +
  // password with Enable API Access, only the sid stored):
  // search/detail/artist/pool reads, local NSFW filtering.
  SourcePreset(name: 'Inkbunny', host: 'https://inkbunny.net'),
  // Rule34 as Kurosearch (§210): tag-based browsing of
  // rule34.xxx; official API needs the user's own
  // api_key + user_id, read-only, NSFW by default.
  SourcePreset(name: 'Rule34 (Kurosearch)', host: 'https://rule34.xxx'),
  // Weasyl (§240): official API, guest frontpage/artist
  // galleries + web search (§257), optional own API key.
  SourcePreset(name: 'Weasyl', host: 'https://www.weasyl.com'),
  // Itaku (§255, §287): public JSON preset; guest or
  // optional website session, reads read-only.
  // tag search, artist galleries, sections as pools.
  SourcePreset(name: 'Itaku', host: 'https://itaku.ee'),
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
  // itch.io (§440, Okami): another shop next to BOOTH in
  // Commissions / Shop, guest read-only listings/search/
  // creator/detail; buying stays manual on itch.io.
  SourcePreset(name: 'itch.io', host: 'https://itch.io'),
  // Sheezy.Art (§482, Okami): general art community, preset
  // like anthro.art/DeviantArt — the site publishes no
  // reader API, so guest browse/search/artist/detail read
  // its public HTML and the optional website session
  // unlocks the account rating view. Read-only; like/
  // follow writes wait for a HAR.
  SourcePreset(name: 'Sheezy.Art', host: 'https://sheezy.art'),
  // Tumblr (§646, Okami): one more base option. A blog's
  // native RSS already reads in Feeds; Gallery/Submit are
  // prepared without inventing OAuth or an API key —
  // posting needs the user's own registered Tumblr app.
  SourcePreset(name: 'Tumblr', host: 'https://www.tumblr.com'),
  // Newgrounds (§646, Okami): RSS feeds already grouped
  // in Feeds; Submit Game/Animation/Audio/Art/Dump/Blog
  // prepared (own work only), Gallery Movies/Video is
  // the planned preset half.
  SourcePreset(name: 'Newgrounds', host: 'https://www.newgrounds.com'),
  // PawPalz (§647, Okami): 18+ furry social network,
  // Global/Newest feed, Stories/Clips/groups/PawMart.
  // No public API/RSS found: manual website session,
  // Gallery/Feeds/Submit prepared, HAR wires it.
  SourcePreset(name: 'PawPalz', host: 'https://www.pawpalz.us'),
  // MangaDex (§661, Okami): General source, public guest
  // API. Manga are pools, chapters pool posts, pages
  // reader children; pool language selectable, preferred
  // from the app locale (en/es). Read-only, no account.
  SourcePreset(name: 'MangaDex', host: 'https://mangadex.org'),
  // Hanime (§669, Okami): NSFW preset behind the NSFW
  // gate. Gallery reads the public browse/images page
  // (channels = search tags, e.g. furry); Streaming/Video
  // already exist in Multimedia. Guest reads the public
  // page, optional website session; no invented API —
  // a wall answers honestly and waits for a HAR.
  SourcePreset(name: 'Hanime', host: 'https://hanime.tv'),
  // §674 Picarto artwork Gallery: guest reads the public
  // artwork/recent page, optional website session; the
  // official API already covers live channels in
  // Streaming/Feeds. Artwork/detail wiring waits for a
  // HAR — a wall answers honestly, nothing invented.
  // Shop/commissions sit in Commissions Shop catalog.
  SourcePreset(name: 'Picarto', host: 'https://picarto.tv'),
  // Pawchive (§689, Okami): Kemono-based public archive
  // of Patreon/Fanbox/SubscribeStar creators. Guest API
  // reads (recent/search/creator/post), optional manual
  // website session for account favorites, no API key.
  // Read-only in the app, out of Submit; NSFW-classified,
  // hidden while NSFW is off.
  SourcePreset(name: 'Pawchive', host: 'https://pawchive.pw'),
  // ToonKotsu (§694, Okami): manga/manhwa/manhua reader,
  // Gallery alternative to MangaDex. Guest reads the
  // public JSON API, optional manual website session,
  // no API key. Manga are pools, chapters pool posts,
  // pages reader children (AES-CTR page blobs decrypted
  // in the app). Read-only, out of Submit.
  SourcePreset(name: 'ToonKotsu', host: 'https://toonkotsu.com'),
  // VerComicsPorno (§993, Okami): adult comics in
  // Spanish, translated cartoon/furry/western. Manga/
  // Series only (never Gallery), guest HTML reads,
  // optional website session for Cloudflare, no API
  // key, NSFW always, read-only, Bookmarks not likes.
  SourcePreset(name: 'VerComicsPorno', host: 'https://vercomicsporno.com'),
  // VerMangaPorno (§1007, Okami HAR): adult manga/
  // doujinshi in Spanish, same PanelPress family.
  // Manga/Series only (never Gallery), guest HTML
  // reads, optional website session, no API key,
  // NSFW always, read-only, Bookmarks not likes.
  SourcePreset(name: 'VerMangaPorno', host: 'https://vermangasporno.com'),
  // HentaiDB (§996, Okami): adult manga/doujinshi in
  // English plus hentai OVAs. Two faces, never mixed:
  // this preset is the Manga/Series reading face, the
  // Streaming preset is the video face. Guest only —
  // new domain with low trust signals, so no password,
  // account or website session is offered, no API key.
  // NSFW always, read-only, Bookmarks not likes.
  SourcePreset(name: 'HentaiDB', host: 'https://hentaidb.xyz'),
  // Hanimu (§1097, Okami HARs): adult manga/
  // doujinshi. Manga/Series only (never Gallery, not
  // dual), guest JSON API reads, optional website
  // session (shared account with its Streaming
  // face), no API key, NSFW always, read-only,
  // Bookmarks not likes (manga has no account
  // favourite), hard minor block.
  SourcePreset(name: 'Hanimu', host: 'https://hanimu.tv'),
  // nhentai (§994, Okami): adult doujinshi/manga
  // archive. Manga/Series only (never Gallery),
  // guest API v2 reads, optional website session,
  // no API key offered, NSFW always, read-only,
  // Bookmarks not likes, hard minor block.
  SourcePreset(name: 'nhentai', host: 'https://nhentai.net'),
  // TMOHentai (§997, Okami): doujinshi hentai en
  // español. Manga/Series only (never Gallery),
  // guest HTML reads, optional website session, no
  // API key, NSFW always, read-only, Bookmarks not
  // likes, hard minor block (site lists lolicon/
  // shotacon categories, never offered).
  SourcePreset(name: 'TMOHentai', host: 'https://tmohentai.app'),
  // Comix (§995, Okami): manga/manhwa/manhua reader.
  // Manga/Series only (never Gallery), guest reads,
  // optional website session for the account library,
  // no API key, read-only, Bookmarks/Status local.
  SourcePreset(name: 'Comix', host: 'https://comix.ws'),
  // BatCave (§1011, Okami HARs): western comics.
  // Manga/Series only (never Gallery), guest reads
  // proven by HAR, optional website session, no API
  // key, mixed rating, read-only, Bookmarks not
  // likes, hard minor block (mixed).
  SourcePreset(name: 'BatCave', host: 'https://batcave.biz'),
  // MyHentaiGallery + MyMangaGallery (§1008, HARs):
  // Manga/Series only (never Gallery), guest reads,
  // optional website session, heart = account
  // favourite, no API key, NSFW always, hard minor
  // block.
  SourcePreset(name: 'MyHentaiGallery', host: 'https://myhentaigallery.com'),
  SourcePreset(name: 'MyMangaGallery', host: 'https://mymangagallery.com'),
  // Nyiff (§1188, Okami, valoración 2026-12-29):
  // furry NSFW comic reader beside nhentai.
  // Manga/Series only (never Gallery), guest-only
  // (no sign-in/favourite on the site), no API
  // key, NSFW always, read-only, Bookmarks not
  // likes, hard minor block (child/young/cub).
  SourcePreset(name: 'Nyiff', host: 'https://nyiff.net'),
  // LionWebsite (§1280, Okami, HAR 2026-12-30):
  // furry NSFW comics beside Nyiff. Manga/Series
  // only (never Gallery), guest-only (no sign-in/
  // favourite proven), no API key, NSFW always,
  // read-only, Bookmarks not likes, hard minor
  // block (shotacon/lolicon vocabulary).
  SourcePreset(name: 'LionWebsite', host: 'https://h.lionwebsite.xyz'),
  // Yiff Party (§1280, Okami, HAR 2026-12-30):
  // furry NSFW image board. Gallery only (never
  // Manga), guest-only (no sign-in/account
  // favourite proven; anonymous upvote is the
  // site's vote, not a favourite), no API key,
  // NSFW always, read-only, Bookmarks not likes,
  // premium blur never painted, hard minor block.
  SourcePreset(name: 'Yiff Party', host: 'https://yiff-party.com'),
];

/// §660 guest matrix (Okami rule): a source whose sign-in
/// is forced offers no Guest option, like FurAffinity.
/// Evidence-based only — public guest stays where it works:
/// boorus/Philomena, DeviantArt RSS, Yerf, Bluesky public
/// AppView, Pixiv public Discovery/ranking/search,
/// anthro.art, Inkbunny/Weasyl APIs, Itaku public JSON,
/// WildDream, BOOTH/itch.io shops, Tumblr RSS, Newgrounds
/// public pages/RSS. F-List left guest in §680: tablet
/// Anonymous browse answered the warning/login page and
/// painted "No posts" — character search/gallery need
/// the website session (public profile-link import in
/// Characters still works without it). SoFurry
/// stays guest: public browse is not proven login-forced
/// (§659), only challenged/empty on one desktop read.
/// Login-forced: FurAffinity, Rule34 API credentials,
/// Komga own server key, Pixiv R-18 (R18 needs the Pixiv
/// session; general Pixiv guest stays), PawPalz 18+
/// (feed requires an account, §647), F-List (§680) and
/// Sheezy.Art (§681: Okami tablet guest browse did not
/// load; indexed public pages are not a working guest
/// Gallery, so only the website session is offered).
bool sourceGuestAllowed(String host) =>
    !isFurAffinityHost(host) &&
    !isRule34Host(host) &&
    !isPixivR18Host(host) &&
    !isPawpalzHost(host) &&
    !isFListHost(host) &&
    !isSheezyHost(host);

/// §1038 (Okami 2026-12-25 20:30 CST): sources with no
/// account in the app at all — guest is the only mode,
/// never Sign in, username, password, API key or website
/// session. HentaiDB (§996/§1009 guest only, new domain:
/// no password/account/session ever) was missing here,
/// so Edit account offered Sign in and saving fell into
/// API-key recovery for a key that does not exist.
/// IWIFTP had the same omission. Paused Twitter keeps
/// its own guest handling in the form.
/// §1042 (Okami 2026-12-25 20:38 CST): VerComicsPorno
/// and VerMangaPorno are guest sources because the
/// sites really have no sign-in at all — §1007/§1037
/// wrongly offered them a website session. Guest only,
/// Bookmarks, no heart (already hidden in likes).
bool sourceGuestOnly(String host) =>
    isYerfHost(host) ||
    isAnthroArtHost(host) ||
    isFursuitDbHost(host) ||
    isFurPicHost(host) ||
    isIwiftpHost(host) ||
    isHentaiDbHost(host) ||
    isVerComicsPornoHost(host) ||
    isVerMangaPornoHost(host) ||
    // §1188: Nyiff has no sign-in either.
    isNyiffHost(host) ||
    // §1280: LionWebsite/Yiff Party guest-only by HAR.
    isLionWebsiteHost(host) ||
    isYiffPartyHost(host);

/// §673 verified auth matrix (Okami: Hanime also asked for
/// an API, but Hanime has no API). A mode is offered only
/// when that source really supports it — never because a
/// sibling source does. Guest/web = public reads plus an
/// optional manual website session (checkmark, never
/// auto-saved); API/OAuth/app-password only where verified
/// (boorus/Philomena, Inkbunny, Weasyl, itch.io, Rule34
/// Kurosearch credentials, Bluesky app password, SoFurry
/// PAT/OAuth, DeviantArt OAuth, Komga own server).
/// Hanime, PawPalz, Sheezy, Tumblr and Newgrounds have no
/// reader API key to ask for: Hanime/Tumblr/Newgrounds are
/// guest + optional web session; PawPalz (§672) and
/// Sheezy (§681) are web-session only, no guest.
bool sourceWebsiteSessionOnly(String host) =>
    isFurAffinityHost(host) ||
    isPixivHost(host) ||
    isBoothHost(host) ||
    isFanboxHost(host) ||
    isRedditHost(host) ||
    isFListHost(host) ||
    isWildDreamHost(host) ||
    isItakuHost(host) ||
    isPawpalzHost(host) ||
    isHanimeHost(host) ||
    isPawchiveHost(host) ||
    isToonkotsuHost(host) ||
    // §1042: VerComicsPorno/VerMangaPorno left this
    // list — no sign-in exists there, guest only.
    isNhentaiHost(host) ||
    isTmoHentaiHost(host) ||
    isComixHost(host) ||
    isBatCaveHost(host) ||
    isMyGalleryHost(host) ||
    // §1097: Hanimu sign-in is the site's own
    // /signin (password + Google OAuth); website
    // session only, guest reads stay. Not guest-only:
    // the account is real (shared with Streaming).
    isHanimuHost(host) ||
    isMangaDexHost(host) ||
    isSheezyHost(host) ||
    isTumblrHost(host) ||
    isNewgroundsHost(host) ||
    _bareHost(host) == 'picarto.tv' ||
    isCustomHostWebsiteSessionHost(host);

/// §699 web-session rule (Okami 2026-12-18): a source
/// that cannot sign in with a direct username+password
/// typed in the app must offer the embedded website
/// session (manual checkmark, never auto-saved) wherever
/// the site itself has a sign-in. That covers the
/// website-session-only sources above plus the API-key /
/// OAuth sources whose password is never typed here
/// (Philomena, Danbooru family, Inkbunny, Weasyl,
/// itch.io, Yerf VCL sign-in to create its key,
/// DeviantArt/SoFurry OAuth on the site, Rule34
/// Kurosearch Account). Exempt, honestly: guest-only
/// sources with no account at all (Yerf Archive, IWIFTP,
/// anthro.art, FursuitDb, FurPic), Bluesky (direct
/// identifier + app password typed in the app), Komga
/// and own servers (own-server credential; a web cookie
/// is not what their API reads) and paused Twitter.
bool sourceOffersWebSession(String host) =>
    !sourceGuestOnly(host) &&
    (sourceWebsiteSessionOnly(host) ||
        isPhilomenaHost(host) ||
        isDanbooruUploadHost(host) ||
        _bareHost(host) == 'danbooru.donmai.us' ||
        isInkbunnyHost(host) ||
        isWeasylHost(host) ||
        isItchHost(host) ||
        isYerfVclHost(host) ||
        isDeviantArtHost(host) ||
        isSoFurryHost(host) ||
        isRule34Host(host));

/// Whether Add/Manage may show an API-key field for [host].
/// False for every website-session-only source above, for
/// OAuth-only DeviantArt and for guest-only sources.
bool sourceOffersApiKeyField(String host) =>
    !sourceWebsiteSessionOnly(host) &&
    !sourceGuestOnly(host) &&
    !isDeviantArtHost(host) &&
    !isMangaDexHost(host) &&
    !isTwitterHost(host);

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

/// Default state of the AI checkbox (§119): on only for
/// blep.art and Tantabus; the user can switch it either way.
bool isAiSourceHost(String host) =>
    const {'blep.art', 'tantabus.ai'}.contains(_bareHost(host));

/// AI tag blacklist applied when the global AI switch is
/// off (task 9): DeviantArt's local `ai_generated` tag (from
/// `isAiGenerated`, never written to the account), Bluesky
/// hashtags and the same tags on every other source.
const List<String> aiTagBlacklist = [
  'ai_generated',
  'ai-generated',
  'ai_art',
  'ai-art',
  'generated_by_ai',
  'ai',
];

/// Canonical form for the blacklist comparison: sources
/// spell the same tag differently (DeviantArt
/// `ai_generated`, Bluesky hashtags `#AIArt` / `#ai-generated`
/// lowercased to `aiart` / `ai-generated`), so case, a
/// leading `#` and `-`/`_`/space separators do not matter.
/// The comparison stays exact on the canonical form, so
/// `aim` or `said` never match `ai`.
String _canonicalAiTag(String tag) => tag
    .toLowerCase()
    .trim()
    .replaceFirst(RegExp(r'^#+'), '')
    .replaceAll(RegExp(r'[-_\s]+'), '');

bool hasAiTag(Iterable<String> tags) {
  final Set<String> normalized = tags.map(_canonicalAiTag).toSet();
  return aiTagBlacklist.map(_canonicalAiTag).any(normalized.contains);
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
  'e-hentai.org': 'Website session (optional)',
  'exhentai.org': 'Website session (required)',
};

String? customHostSignInMethod(String input) {
  String name = input.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) name = uri.host;
  name = name.split('/').first;
  if (name.startsWith('www.')) name = name.substring(4);
  // §261: a Dev Tools JSON gallery spec is guest-only.
  if (JsonGallerySpecs.instance.forHost(name) != null) {
    return 'Guest (JSON gallery spec from Dev Tools)';
  }
  return customHostSignInMethods[name];
}

bool isCustomHostOnlySource(String input) =>
    customHostSignInMethod(input) != null;

/// Account/source categories (Okami 2026-12-12), in display
/// order for Manage accounts and the compact source selector.
enum SourceCategory {
  furry('Furry'),
  brony('Brony'),
  commissionsShop('Commissions / Shop'),
  characters('Characters'),
  general('General');

  const SourceCategory(this.label);
  final String label;
}

const Map<String, SourceCategory> _sourceCategoriesByHost = {
  // Furry
  'e621.net': SourceCategory.furry,
  'e926.net': SourceCategory.furry,
  'blep.art': SourceCategory.furry,
  'furaffinity.net': SourceCategory.furry,
  'sofurry.com': SourceCategory.furry,
  'tailspace.com': SourceCategory.furry,
  'furpic.net': SourceCategory.furry,
  'anthro.art': SourceCategory.furry,
  'yerf.metafur.org': SourceCategory.furry,
  'vcl.yerf.org': SourceCategory.furry,
  'iwiftp.yerf.org': SourceCategory.furry,
  'wilddream.net': SourceCategory.furry,
  'db.fursuit.me': SourceCategory.furry,
  'inkbunny.net': SourceCategory.furry,
  'weasyl.com': SourceCategory.furry,
  'itaku.ee': SourceCategory.furry,
  'furrynetwork.com': SourceCategory.furry,
  'furrystation.com': SourceCategory.furry,
  'aryion.com': SourceCategory.furry,
  'yiff.life': SourceCategory.furry,
  'nyiff.net': SourceCategory.furry,
  'lionwebsite.xyz': SourceCategory.furry,
  'h.lionwebsite.xyz': SourceCategory.furry,
  'yiff-party.com': SourceCategory.furry,
  'snootbooru.com': SourceCategory.furry,
  // FurTrack is fursuit photos, not commissions (Okami 2026-12-12).
  'furtrack.com': SourceCategory.furry,
  'furbooru.org': SourceCategory.furry,
  'pawpalz.us': SourceCategory.furry,
  // Brony
  'derpibooru.org': SourceCategory.brony,
  'derpiboo.ru': SourceCategory.brony,
  'tantabus.ai': SourceCategory.brony,
  'ponybooru.org': SourceCategory.brony,
  // Commissions / Shop (Custom Hosts classified by host only;
  // this grants no preset or recommendation)
  'booth.pm': SourceCategory.commissionsShop,
  'itch.io': SourceCategory.commissionsShop,
  'artistalley.org': SourceCategory.commissionsShop,
  'commissions.gg': SourceCategory.commissionsShop,
  'ych.art': SourceCategory.commissionsShop,
  'ych.commishes.com': SourceCategory.commissionsShop,
  'commiss.io': SourceCategory.commissionsShop,
  'vgen.co': SourceCategory.commissionsShop,
  'furforge.com': SourceCategory.commissionsShop,
  'furych.com': SourceCategory.commissionsShop,
  // Characters
  'f-list.net': SourceCategory.characters,
  'toyhou.se': SourceCategory.characters,
  // General is the fallback; listed for the documented table.
  'bsky.app': SourceCategory.general,
  'deviantart.com': SourceCategory.general,
  'pixiv.net': SourceCategory.general,
  'fanbox.cc': SourceCategory.general,
  'danbooru.donmai.us': SourceCategory.general,
  'sheezy.art': SourceCategory.general,
  'tumblr.com': SourceCategory.general,
  'newgrounds.com': SourceCategory.general,
  'mangadex.org': SourceCategory.general,
  'hanime.tv': SourceCategory.general,
  'pawchive.pw': SourceCategory.general,
  'toonkotsu.com': SourceCategory.general,
  'vercomicsporno.com': SourceCategory.general,
  'vermangasporno.com': SourceCategory.general,
  'hentaidb.xyz': SourceCategory.general,
  'hanimu.tv': SourceCategory.general,
  'nhentai.net': SourceCategory.general,
  'tmohentai.app': SourceCategory.general,
  'comix.ws': SourceCategory.general,
  'batcave.biz': SourceCategory.general,
  'myhentaigallery.com': SourceCategory.general,
  'mymangagallery.com': SourceCategory.general,
};

String _bareHost(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) name = uri.host;
  name = name.split('/').first;
  if (name.startsWith('www.')) name = name.substring(4);
  return name;
}

/// The one category a source belongs to; unknown/custom hosts
/// fall back to General.
SourceCategory sourceCategoryForHost(String host) {
  final String bare = _bareHost(host);
  final SourceCategory? direct = _sourceCategoriesByHost[bare];
  if (direct != null) return direct;
  // §1280: preset subdomains (h.lionwebsite.xyz)
  // inherit their parent domain's category.
  final int dot = bare.indexOf('.');
  if (dot > 0) {
    return _sourceCategoriesByHost[bare.substring(dot + 1)] ??
        SourceCategory.general;
  }
  return SourceCategory.general;
}

/// Default state of the NSFW checkbox (§119): on only for
/// the exclusively-NSFW sources, F-List entirely and Pixiv
/// R-18; the user can switch it either way.
bool isNsfwClassifiedSourceHost(String host) =>
    isPixivR18Host(host) ||
    _bareHost(host) == 'f-list.net' ||
    _bareHost(host) == 'rule34.xxx' ||
    isRule34KurosearchFrontendHost(host) ||
    _bareHost(host) == 'pawpalz.us' ||
    _bareHost(host) == 'hanime.tv' ||
    // §689: adult creator archive, NSFW by default.
    _bareHost(host) == 'pawchive.pw' ||
    // §993: adult comics, NSFW by default.
    _bareHost(host) == 'vercomicsporno.com' ||
    // §1007: adult manga, NSFW by default.
    _bareHost(host) == 'vermangasporno.com' ||
    // §996: adult archive, NSFW by default.
    _bareHost(host) == 'hentaidb.xyz' ||
    // §1097: adult archive, NSFW by default.
    _bareHost(host) == 'hanimu.tv' ||
    // §994: adult archive, NSFW by default.
    _bareHost(host) == 'nhentai.net' ||
    // §1188: adult archive, NSFW by default.
    _bareHost(host) == 'nyiff.net' ||
    // §1280: adult archives, NSFW by default.
    isLionWebsiteHost(host) ||
    isYiffPartyHost(host) ||
    // §997: adult doujinshi, NSFW by default.
    _bareHost(host) == 'tmohentai.app' ||
    // §1008: adult archives, NSFW by default.
    isMyGalleryHost(host) ||
    // §679: adult file archive, NSFW by default.
    _bareHost(host) == 'iwiftp.yerf.org' ||
    // Almost everything is adult except Non-H (§212/§213):
    // NSFW by default, hidden while NSFW is off.
    isEhentaiFamilyHost(host);

/// Effective NSFW checkbox for a source: the user's explicit
/// override when set, otherwise the source default.
bool sourceNsfwChecked(String host) =>
    ContentMarks.instance.sourceMarkOverride(host, ai: false) ??
    isNsfwClassifiedSourceHost(host);

/// Effective AI checkbox for a source: the user's explicit
/// override when set, otherwise the source default.
bool sourceAiChecked(String host) =>
    ContentMarks.instance.sourceMarkOverride(host, ai: true) ??
    isAiSourceHost(host);

/// Hidden from every source list while the global NSFW
/// switch is off (§111): sources whose NSFW checkbox is on,
/// by default or by the user's hand. Accounts/subscriptions
/// are kept, only hidden.
bool sourceHiddenWhenNsfwOff(String host) => sourceNsfwChecked(host);

/// §674: one Rule34 row in every source list. A saved
/// Kurosearch-frontend identity next to the preset/API
/// identity is the same source twice (Okami's sheet
/// showed both, one labelled with the rejected
/// variant); keep the credentialed preset identity —
/// displayed as Kurosearch via linkToDisplay — and drop
/// the duplicate frontend row. A lone frontend identity
/// stays, so nobody loses their only Rule34 entry.
bool isRule34KurosearchFrontendHost(String host) {
  final Uri? uri = Uri.tryParse(host.trim());
  if (uri == null) return false;
  final String name = uri.host.toLowerCase();
  // §686: published Kurosearch, plus the old r34-react demo
  // identity a saved list may still carry (dedupe only —
  // the demo is never opened or read).
  return name == 'kurosearch.com' ||
      name == 'www.kurosearch.com' ||
      (name == 'kurozenzen.github.io' && uri.path.startsWith('/r34-react'));
}

List<Identity> dedupeRule34Identities(List<Identity> identities) {
  // §703: isRule34Host now includes kurosearch.com, so
  // the preset check must name the internal API host
  // itself or a lone Kurosearch identity dedupes itself.
  final bool hasPreset = identities.any((identity) {
    final String name = _bareHost(identity.host);
    return name == 'rule34.xxx' || name == 'api.rule34.xxx';
  });
  if (!hasPreset) return identities;
  return [
    for (final Identity identity in identities)
      if (!isRule34KurosearchFrontendHost(identity.host)) identity,
  ];
}

/// Identities grouped category → host → accounts, categories in
/// [SourceCategory] order, hosts and accounts alphabetical.
Map<SourceCategory, Map<String, List<Identity>>> groupIdentitiesByCategory(
  List<Identity> identities,
) {
  final Map<SourceCategory, Map<String, List<Identity>>> grouped = {};
  for (final Identity identity in identities) {
    grouped
        .putIfAbsent(sourceCategoryForHost(identity.host), () => {})
        .putIfAbsent(identity.host, () => [])
        .add(identity);
  }
  final Map<SourceCategory, Map<String, List<Identity>>> ordered = {};
  for (final SourceCategory category in SourceCategory.values) {
    final Map<String, List<Identity>>? hosts = grouped[category];
    if (hosts == null) continue;
    final List<String> sortedHosts = hosts.keys.toList()
      ..sort(
        (a, b) => linkToDisplay(
          a,
        ).toLowerCase().compareTo(linkToDisplay(b).toLowerCase()),
      );
    ordered[category] = {
      for (final String host in sortedHosts)
        host: hosts[host]!
          ..sort(
            (a, b) => a.usernameOrAnon.toLowerCase().compareTo(
              b.usernameOrAnon.toLowerCase(),
            ),
          ),
    };
  }
  return ordered;
}

/// Classification label under a source name (Okami
/// 2026-12-12 §119), from its two checkboxes: neither on
/// reads `Mixed`, only NSFW `NSFW · Mixed`, only AI
/// `AI · Mixed`, and both on `NSFW · AI` with no Mixed.
/// [nsfw]/[ai] override the effective checkbox state, for
/// previews and tests.
String sourceMarksLabel(String host, {bool? nsfw, bool? ai}) {
  final bool nsfwOn = nsfw ?? sourceNsfwChecked(host);
  final bool aiOn = ai ?? sourceAiChecked(host);
  return switch ((nsfwOn, aiOn)) {
    (true, true) => 'NSFW · AI',
    (true, false) => 'NSFW · Mixed',
    (false, true) => 'AI · Mixed',
    (false, false) => 'Mixed',
  };
}

/// Same label as [sourceMarksLabel], named for the
/// Add-source surfaces that show it before adding.
String sourceDefaultClassLabel(String host, {bool? nsfw, bool? ai}) =>
    sourceMarksLabel(host, nsfw: nsfw, ai: ai);

/// §992 (Okami 2026-12-24 19:24 CST): E-Hentai and
/// ExHentai centre on community manga and comics, so
/// they appear in Manga/Series too, not only in
/// Gallery, complete in both. Dual membership, not a
/// move: the same saved identity lists in both
/// variants. They stay Custom Host only — no preset
/// entry is added here. §1455 (Okami 2027-01-02
/// 10:09 CST): Tailspace left this full-dual class —
/// in Manga it shows only its pools, never the Home
/// posts; in Gallery it stays complete (see
/// [isPoolsOnlyDualSource]).
bool isDualGalleryMangaSource(String host) => isEhentaiFamilyHost(host);

/// §707 (Okami 2026-12-18 22:27-22:32 CST): Gallery is
/// the community variant; Manga/Series is the publishers
/// variant. A source belongs to Manga/Series when it is a
/// manga/comic series source: MangaDex, ToonKotsu, the
/// user's own Komga server (manga and American comics),
/// own Nextcloud/WebDAV series folders, the IWIFTP file
/// archive, an official publisher host, or a §992 dual
/// community manga/comic source. Publisher
/// hosts are classified here so a saved/future identity
/// lands in Manga/Series; no preset/adapter is invented
/// for a publisher without a verified route/HAR.
bool isMangaSeriesSource(String host, {Map<String, String>? headers}) {
  if (isKomgaIdentity(headers)) return true;
  if (isDualGalleryMangaSource(host) ||
      isMangaDexHost(host) ||
      isToonkotsuHost(host) ||
      isVerComicsPornoHost(host) ||
      isVerMangaPornoHost(host) ||
      isNhentaiHost(host) ||
      isNyiffHost(host) ||
      isLionWebsiteHost(host) ||
      isTmoHentaiHost(host) ||
      isComixHost(host) ||
      isBatCaveHost(host) ||
      isMyGalleryHost(host) ||
      isHentaiDbHost(host) ||
      isHanimuHost(host) ||
      isIwiftpHost(host)) {
    return true;
  }
  final String lower = host.trim().toLowerCase();
  // Own Nextcloud/WebDAV series folder identity.
  if (lower.contains('/remote.php/dav/') ||
      lower.contains('/remote.php/webdav') ||
      lower.contains('/dav/files/') ||
      lower.endsWith('/dav') ||
      lower.contains('/webdav/')) {
    return true;
  }
  const Set<String> publishers = {
    'webtoons.com',
    'tapas.io',
    'mangaplus.shueisha.co.jp',
    'viz.com',
    'marvel.com',
    'dc.com',
    'imagecomics.com',
    'darkhorse.com',
    'idwpublishing.com',
    'boom-studios.com',
    'kodansha.us',
    'yenpress.com',
    'sevenseasentertainment.com',
  };
  final String bare = _bareHost(host);
  return publishers.any(
    (String publisher) => bare == publisher || bare.endsWith('.$publisher'),
  );
}

/// §707: community Gallery source = not Manga/Series,
/// except the §992 dual sources, which are community
/// Gallery sources and Manga/Series sources at once.
bool isCommunityGallerySource(String host, {Map<String, String>? headers}) =>
    isDualGalleryMangaSource(host) ||
    !isMangaSeriesSource(host, headers: headers);

/// §1454 (Okami 2027-01-02 10:07 CST): dual solo-pools.
/// A community Gallery source that already has a pools
/// page wired in the app (native pools like e621 and
/// Philomena comic:/series:, or the synthetic pools the
/// Pools page already lists — FurAffinity chains, Pixiv
/// Collections, SoFurry folders, DeviantArt collections,
/// Yerf artist pools, F-List character images, Pawchive
/// multi-image posts, itch.io collections, Itaku
/// sections, Newgrounds Comics, WildDream Collection)
/// also lists in Manga/Series, where it shows only its
/// pools. Sources without pools (Tumblr, PawPalz,
/// Hanime, Reddit, BOOTH, anthro.art, Bluesky feeds,
/// Twitter lists, Inkbunny with no pool list, Weasyl,
/// Rule34, Sheezy.Art, Picarto, Yiff Party, Custom
/// Hosts) never enter: no pool is invented for them.
/// Native Manga/Series and §992 dual sources are not
/// solo-pools; they keep their full Manga menu.
/// §1455: real and synthetic pools both enter, and
/// Tailspace joins them — Manga Home shows its pools
/// like a manga source Home shows series covers.
bool isPoolsOnlyDualSource(String host, {Map<String, String>? headers}) {
  if (isMangaSeriesSource(host, headers: headers)) return false;
  final String bare = _bareHost(host);
  const Set<String> booruPoolHosts = {
    'e621.net',
    'e926.net',
    'blep.art',
    'danbooru.donmai.us',
  };
  return booruPoolHosts.contains(bare) ||
      isPhilomenaHost(host) ||
      isFurAffinityHost(host) ||
      isDeviantArtHost(host) ||
      isYerfHost(host) ||
      isPixivHost(host) ||
      isWildDreamHost(host) ||
      isSoFurryHost(host) ||
      isFListHost(host) ||
      isNewgroundsHost(host) ||
      isPawchiveHost(host) ||
      isItchHost(host) ||
      isTailspaceHost(host) ||
      isItakuHost(host);
}

/// §992/§1454: whether [host] lists in the Gallery
/// variant ([mangaMode] false) or the Manga/Series
/// variant (true). Dual sources answer true to both;
/// §1454 solo-pools sources list in Gallery complete
/// and in Manga/Series with pools only; every other
/// source keeps its §707 single variant. The same
/// saved identity lists in both — never a second
/// account, session or favourites store.
bool galleryVariantSourceVisible(
  String host, {
  Map<String, String>? headers,
  required bool mangaMode,
}) => mangaMode
    ? isMangaSeriesSource(host, headers: headers) ||
          isPoolsOnlyDualSource(host, headers: headers)
    : isCommunityGallerySource(host, headers: headers);
